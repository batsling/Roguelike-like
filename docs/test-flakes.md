# Test flakes that were fixed, and how each was found

Moved out of `CLAUDE.md` (19 Oct 2026), word for word, because it is history
rather than a rule: it was 9 KB of a file loaded into every session. **Read it
when a test starts failing only sometimes**, before blaming a random seed — every
one of these was an assertion that was only *usually* true, and the diagnostics
that found them (a stress loop of one test run 40-50 times, printing the board on
failure; diffing a passing and failing run's Control tree) are the reusable part.

- **The same goes for a FAILURE that comes and goes.** `test_map_view.gd::test_the_route_set_is_rebuilt_when_the_run_moves`
  failed on roughly one run in four, on any tree, because it asserted that
  `MapView.route_stars()` DIFFERS after the run moves. It doesn't always:
  that set is the union of the road ahead and the road walked, so stepping along
  the optimal path moves the game you left from one half into the other and
  leaves the union identical — a correct rebuild that reads exactly like a stale
  cache. It now checks the cache against a fresh build instead, which is what
  "rebuilt" meant and is true either way. Before blaming a random graph for a
  varying failure, work out which assertion is only *usually* true.
- **The varying failures that used to live here are FIXED.** All were
  assertions that were only *usually* true, and they are worth reading before
  blaming a seed for a new one.
  - **Shard-only failures** (27 Nov 2026, `tools/gut.sh --parallel`). Running
    the suite in shards drops the tests between two tests of a file, and two
    turned out to pass only because one in between cleaned up:
    `test_camp.gd::test_the_page_makes_camp_with_a_game_in_play` failed every
    time in shard 3/4 because `test_the_record_rides_the_save` applies a save
    and left a resume pending, so the next page built resumed it instead of
    dealing a run (`test_start_panel.gd` had the same leak). Bisected with
    `GUT_SHARD=3/4 GUT_FILES=test_camp` (the shard's share of one file), then
    by stubbing the tests ahead of it one at a time. And
    `test_overworld2.gd::test_a_plain_notice_pops_nothing_up` failed on a fresh
    `user://`: the unlocks the setup earns are announced at the end of its
    frame, inside the test's wait. It settles first and checks by text now.
    And `test_events2.gd::test_the_bag_deals_every_event_before_repeating_one`
    failed once ("devil_room came round again"): its pass is as long as the
    Common pool, and the three-event Rare rung could be dealt out and refill
    inside it. Each rung's record starts again once all of it has been dealt.
  - `test_loot_upgrade.gd::test_an_upgraded_shield_card_gives_one_more_shield`
    (20 Nov 2026) got 3 shields instead of 2 on CI. Shrug it Off is "+1
    Temporary Shield and +1 Random Card", and the random card lands in the pack
    BEFORE the play counts as a card used — so when it is After Image ("whenever
    you use a Card, +1 Temporary Shield"), it pays a shield on the same play.
    Putting an After Image in the pack first reproduces the 3 every time. The
    test now counts the After Images the play dealt out of the total.
    **Its neighbour `test_a_downgraded_shield_card_takes_shield_away`** (5 Dec
    2026), written later for Retro Bat's rolls, had the same hole the other way
    round — 3 Shields less 1 is 2, plus an After Image's is 3 — and failed in one
    shard of a full run; it counts them out the same way now. That is the third
    test this one card pair has bitten: **any test that plays Shrug it Off and
    counts Shields has to count the After Images it dealt.** The fourth was
    `test_a_shield_loss_stops_at_none` (9 Dec 2026), two tests further down the
    same file: 0 Shields stays 0, then a dealt After Image makes it 1. It failed
    in one shard of a full run and counts them out now too. A sweep of every test
    that plays Shrug it Off found a fifth, not yet seen to fail:
    `test_players.gd::test_a_rolled_shield_card_lays_its_roll_and_identifies_it`.
    It plays as Retro Bat, where a dealt After Image carries its OWN hidden roll
    and pays 1 + roll. So counting it out as one Shield is wrong there (a -1
    After Image pays none). That test HOLDS THE DEAL BACK instead: it listens for
    `GameState.loot_offered` and places nothing, and an offer someone listens
    for is never put in the pack. Holding it back is the sturdier fix wherever
    the dealt card is not what the test is about.
  - `test_overworld2.gd::test_dash_offers_every_connected_game_and_spends_a_charge`
    (PR #375, 26 Nov 2026) got 3 Dash targets where it counted 4, on a branch
    that never touched the offering. The Dash list leaves RIFT games out
    (docs/rifts-design.md §7, `_dash_list`) and the test counted every
    un-bashed neighbour; path rifts sit on the start routes, so it failed
    whenever the start happened to touch one. It now counts what a Dash can
    name: un-bashed and not `RunGraph.is_rift_game`.
  - `test_overworld2.gd::test_every_relic_on_offer_is_drawn_with_a_picture`
    (PR #375, 26 Nov 2026) failed "there was a relic on offer to check" once in
    a local full-suite run and never in 15 runs of it alone, so what the earlier
    tests change is part of it. A chest that is rolled always holds a relic
    (`Data.roll_chest` falls back to the whole pool, `Locations.pick` never
    draws nothing from a full one), so the screen had no chest at all: the test
    HOPED the random report would pay one. It now queues a chest before the
    report, as `test_every_chest_the_report_dropped_is_on_the_screen_together` does.
  - **The GUT job crashing on "Message queue out of memory"** (PR #375, 26 Nov
    2026), in `Container::_sort_children` during
    `test_overworld2.gd::test_the_popup_opens_clear_of_the_header_bar`, then
    signal 11. No assertion failed, and the same commit passed on the next run.
    The 5,000 log lines before it are the previous test's orphan list, so the
    cause is NOT caught yet. It sits with the signal-11 crashes below: deep in
    `test_overworld2`, once its orphans number in the thousands. Raising
    `memory/limits/message_queue/max_size_mb` would hide it rather than find it;
    if it recurs, log the queue's size per test to see which one fills it.
    **It recurred on 28 Nov 2026** (the rank-up wheel / one-map branch, CI run
    1543), again in `Container::_sort_children`, this time during
    `test_game_choice_modal.gd::test_key_roads_are_drawn_only_while_a_key_is_held`
    on the 0/2 machine. The same half of the split (shards 0–3 of 8) passed
    locally, 1,894 of 1,894, so it is still a CI-only crash and still not caught;
    the per-test queue log is the next step.
  - **CI's GUT job crashing with signal 11** (main on 19 Nov 2026, PR #366
    twice on 20 Nov), at a random point after `test_overworld2`'s orphan
    list, with no failed assertion. Each crash log that reaches back far enough
    shows "Trying to call a lambda with an invalid instance" and "Error calling
    deferred method: '…<anonymous lambda>': Instance is null" just before it — a
    lambda written in an instance method and put on the deferred queue, whose
    object (a screen a test opened and left in the same frame) was freed first.
    Godot 4.6 can then read freed memory naming it (the `TextParagraph::` in the
    message was whatever reused the slot). It never reproduced locally, where
    the stale lambda is simply skipped. Four sites did it (the haul screen's
    inventory redraw, the loot drop's Take focus, both pickers' look refresh);
    each now defers a METHOD, which the queue drops by ObjectID when its object
    is gone, and `test_no_deferred_lambdas.gd` refuses the pattern in instance
    code (it fails on exactly those four lines without the fix).
  - `test_statuses.gd::test_a_shielded_body_dies_once_the_shield_is_gone`
    (20 Nov 2026) failed "and this one killed it" in one local full-suite run,
    on a branch that never touched statuses, and passed on every rerun — 0 in 40
    in a stress loop of the same scenario, so the cause was NOT caught in the
    act. The test stood the offering's random enemy, ran a board turn and
    expected the next goal hit to kill it; both known ways for that to be only
    usually true apply — an ability spending the turn on itself (a Revola's
    Defensive Stance shields it again, so the hit only strips that shield) and
    an enemy authored with more than one Health. It now arranges the case:
    `_disarm_board()` and the body set to 1 Health, as the rest of the file's
    board tests do. Its neighbour that counts the shield left after a turn got
    the `_disarm_board()` too.
  - `test_gameloop2.gd::test_reporting_a_game_moves_nobody_out_in_the_wilds`
    (9 Nov 2026) failed on CI with "[2] expected to equal [4]: so nobody
    walked", about one run in 200, on a PR that never touched the loop. The
    first guess (the setup report standing up a random roster body) was wrong;
    a stress test running the scenario 400 times in one process, printing the
    board after each step, showed `a` moving 4 -> 2 at the SECOND PICK, not the
    report: `choose_game` can roll a second body that lands in `a`'s lane and
    shoves it on before `Fixtures.choose_solo` despawns that body again. The
    test read `a`'s column before the pick; it now reads it after (0 in 1,500).
    A `choose_solo` despawns the second body but cannot unshove what it pushed.
  - `test_overworld2.gd::test_beating_a_game_pays_a_chest_scaled_by_what_you_killed`
    (2 Nov 2026) got a Huge chest of 5 instead of a Large of 3, on CI's push run
    of a commit whose pull-request run passed. Path rifts are dealt onto the
    start routes (docs/rifts-design.md), and a rift game doubles the win's own
    point in `GameLoop2.claim_chests`, so `_pick_solo(0)` on a rift made 2 + 2.
    Forcing `current_game_id` onto one of `RunGraph._rift_games` reproduced the
    5 every time. The test now stands on a plain game.
  - `test_overworld2.gd::test_report_goal_met_defeats_and_drops` (2 Nov 2026)
    counted 3 bodies where the escort plus the road's `end_spawns` made 2. The
    road's end-of-game spawn is a spawn event, and on a multiple of the tier it
    is the CAPSTONE: a boss on top, not counted in `end_spawns`. Setting
    `spawn_events` one short of the band reproduced it whenever the road stood
    anything up. The curse tests had already met this (`_arrange_a_plain_curse_game`
    restarts the band); this test, `test_beating_the_game_clears_nothing_by_itself`
    and `test_the_report_does_not_hit_a_body_twice_for_one_goal` subtracted
    `end_spawns` without it, and all three now restart the band too.
  - `test_overworld2.gd::test_the_checklist_does_not_rebuild_when_the_board_only_moves`
    (same run) saw new boxes after a lost run, with the panel's stale flag clean.
    `log_attempt` calls `_refresh` itself, so anything the turn changed in the
    play panel's signature was rebuilt inside the turn and the flag was current
    again by the time the test asked. The test already disarmed abilities; the
    two left were statuses on a row (`alternatives_for`, `bonus_objectives_for`):
    Bleed wears a stack when its body swings, and a body on a fire tile takes
    Burn at the start of every turn. A fire tile under each body reproduced the
    CI failure exactly. The test now clears body statuses and tiles, and
    compares the signature before and after, so a new cause names itself
    (`/burn:1` was what the probe printed).
  - `test_title_letters.gd`'s portal and vortex tests (31 Oct 2026) passed or
    failed with the machine's speed. They waited `wait_frames(3)`, which GUT
    counts in `_physics_process`, but the portal only fits itself in `_process`
    (`MenuPortal._process`). On a slow first frame several physics ticks run
    before one process frame, so the test read an unfitted oval (size 0, the
    shader's parameters null). Adding the heading-font rule made the menu's
    first frame slightly heavier and the failure regular. A debug print of
    `portal._last` per frame showed it fitting on the fifth wait. The file now
    waits `wait_process_frames`, the clock the portal and layout run on.
    **`wait_frames` is deprecated in this GUT and means physics frames**: use
    `wait_process_frames` for anything that waits for layout, drawing or `_process`.
  - The same portal test again (10 Nov 2026), failing "and in the same place" by
    0.08 to 2.4px in the full suite and never on its own. The title it redraws
    is spelled from whichever logo letters are unlocked, and by then that is a
    random set drawn by the wins the earlier files recorded; some logo letters
    stand a fraction of a pixel off the line, so a redraw could move the oval.
    A probe that unlocked a random fifth of the letters sixty times moved it
    twice (+0.74 and -0.09px); with starter letters only it never moved. The
    test now empties `TitleUnlocks._unlocked` for itself and puts it back, as
    the file's other tests do. **A test that draws the title is reading every
    earlier file's random unlocks unless it sets them.**
  - `test_card_system.gd::test_simple_cards_of_the_set` (27 Oct 2026) got 2
    shields from Shrug it Off about one run in 400. The card it deals is random
    and reaches the pack before `card_used` fires for Shrug it Off, so a dealt
    After Image shields on the way in. A 400-play stress loop showed the 2 every
    time After Image was dealt and never otherwise; the test now adds whatever
    the dealt card's `card_used` triggers grant.
  - `test_statuses.gd`'s Speed and Marked tests (20 Oct 2026) failed only in
    FULL runs, a different one each time, and never alone or across 80 seeds of
    `seed()`, because the offering's random enemy is not drawn off the global
    seed. They stood a random body and assumed its turn was a step and its
    Health one goal's worth. Forcing each of the 25 ability-carrying enemies'
    abilities onto the body in turn found it: a Host or a Mysterious Tree spends its turn
    without walking. They now call the file's own `_disarm_board()` (and the
    shield test sets the body's Health to 2, as its sibling does), the fix
    CLAUDE.md already names for this.
  - `test_overworld2.gd::test_leaving_the_haul_screen_lands_the_shelf_under_the_board`
    failed roughly one full-suite run in six, and only in a FULL run, which is
    what made it look like cross-file leakage. It isn't: `before_each` →
    `_open_at_first_offering` takes `choose_start(0)`, the first of a **random**
    offering, and once in a while that opening game was one of the ten hubs
    (which sold until §19.7) — at which point walking off its haul screen
    mounted that hub's shelf, exactly as it should. The test then asserted `_shop_panel` was null "while the haul is
    up" and found the OPENING game's shop sitting there. The behaviour was never
    wrong; the test now calls `_ui._clear_shop()` first so it starts from the
    state it is actually about, whatever the opening rolled.
  - `test_overworld2.gd::test_the_page_still_fits_the_window_with_machines_standing_on_it`
    was a **real thin margin, not a bad assertion**: the page with three machines
    under the board measured 616px of the 625px a 720p window leaves, and the
    left column's height rides on the run's random offering and checklist, whose
    goal text wraps differently game to game — so one extra wrapped line
    overflowed it. The page got 26px back out of its own CHROME (both left
    panels' content margin 12->8, the gap between them 10->8, the four gaps
    inside the select panel 8->6), which also widens their text so fewer lines
    wrap at all. The left column now measures 590 and the binding column is the
    RIGHT one at 594 — the board and the pack, which do not wrap.
  - `test_overworld2.gd::test_the_checklist_follows_a_reroll_of_the_board`
    failed about one run in twelve and outlived three attempts to explain it —
    including two confident wrong ones (a mid-test tier crossing, and a
    board-bounds leak), both ruled out by probing the board rather than by
    argument. **`reroll_enemies` rolls each body independently, so two bodies can
    swap enemies WITH EACH OTHER**: a real re-roll, two swaps reported, and the
    board carrying the pair it started with. The checklist GROUPS by when a goal
    settles (`ReportChecklist._bodies_settled_at_the_end` / `_bodies_settled_now`)
    rather than listing the stack in order, so the same two goals in the other
    order render byte for byte the same. Caught by printing the swap count and
    the before/after names: `2 swapped; ["Monkey", "Floating Eye"] -> ["Floating
    Eye", "Monkey"]`. The test stands ONE body now, where the exclusion
    guarantees a different enemy and a reported swap has to change the list.
    **The lesson is the diagnostic, not the fix**: three runs were spent guessing
    because the assertion printed two identical blocks of text and nothing else.
  - `test_enemy_abilities.gd` dropped **one test, and which one depended on the
    seed** — the spawner, the illusionist and the summoned-body payout.
    **The cause was the FOOTPRINT, not the board being full.** All three authored
    their ability as `tier:low`, so `GameLoop2.roll_ability_enemy` drew a RANDOM
    low-tier body — and `_brood_cell` asks `fits_at`, which is about the body's
    footprint (§7.3). A rolled body wider than one cell does not fit the single
    square in front of the spawner, `_brood_cell` answers OFF_FIELD, and nothing
    is laid: correct behaviour ("a spawner with no space simply does not spawn
    this turn"). Those three now name a one-cell body through `_one_cell_selector()`
    (`enemy:<id>`, picked out of the roster by shape rather than hardcoded), and
    `test_a_spawner_with_nowhere_to_lay_a_body_lays_nothing` asserts the other
    half on purpose. If a spawner test starts varying again, look at what the
    selector rolls before anything else.
  - **Eight more in `test_overworld2`, and the same two causes six times over.**
    Found with a stress loop — the one test run 40-50 times in a single process,
    with `before_each`/`after_each` between — which turned "one full run in
    several" into a rate, and then a print of the board on each failure. Before
    blaming a seed, check these two: **the random offering stands a BOSS** about
    one run in seven (a boss is bomb-immune, survives a goal hit, and pays a
    chest of its own on top of the win's), and **the road stands bodies up at the
    end of ANY game** (`pressure()`, §19.5, counted in `last_result["end_spawns"]`),
    so a head count after a report is not a fact about the body you acted on.
    Follow THAT body by instance (`GameLoop2.entry_for`), and stand a known one
    with `_make_front_body(&"monkey")` when the test needs a plain one-hit body.
    A third (until §19.10 retired them): node kinds were dealt per run, so a
    helper that picked "the first game in the catalog" was sometimes standing
    on a Shop, which paid no event.
    **Never run two GUT processes at once**: they share `user://`, race on
    `slot_0.json`, and produce a spray of failures that are not flakes at all.
  - **Two goal-tick tests** (`test_confirming_a_goal_kills_the_enemy_there_and_then`,
    `test_fulfilling_a_follower_goal_defeats_and_drops_it`) failed about one run
    in sixty: a ticked goal is ONE hit, and the offering now and then rolls an
    enemy authored with more Health (a Mysterious Tree has 3), which took the hit,
    stood, and dropped nothing. A stress loop printing the body on failure named
    it. Tests that expect the kill now call `_one_hit(instance)` on the body they
    tick, and so does `_solo_with_bonus` (a bonus pays with its body).
  - `test_items2.gd::test_lords_parasol_takes_the_whole_shelf_for_nothing` counted
    the pack after the sweep and failed when the rolled shelf held an **Ultra
    Duplicator**, which copies the relic swept after it (one more than the shelf).
    It checked each shelf relic by id after that (relic and test removed 17 Nov 2026).
  - `test_overworld2.gd::test_bash_refills_the_slot_from_a_connected_game` failed
    when the run laid a **rift** beside the hub it stands at: `_first_bashable`
    took the first non-Amulet card, and bashing a rift card keeps the slot and
    brings another game through it (`bash_rift`), so no slot was "bashed" and no
    new game appeared. Confirmed by bashing rift cards on purpose in a stress
    loop. Both bash helpers now skip rift and Rift Key cards.
  - `test_overworld2.gd::test_the_page_still_fits_the_window_with_a_shop_on_it`
    failed about one run in three at "needs 642 of 625", and **the random part
    was the CHARACTER**, not the map. With a shop under it the board's width is
    the hero's shield row; three shields made it narrow enough that the pressure
    strip's small print wrapped to a second row (+20px). Found by dumping the
    page's Control tree with sizes on a passing and a failing run and diffing the
    two: same text, same grid, board 406 vs 369px. A layout test that varies is
    usually a WIDTH that varies upstream of a wrap; look for the wrap first.
  - `test_overworld2.gd::test_report_goal_met_defeats_and_drops` failed once in a
    full suite run ("[3] expected to equal [2]") and passed six reruns in a row.
    The random offering had stood **Mysterious Tree**, the one enemy authored at
    **Health 3**: a met goal deals one hit, so the tree took it, survived stunned
    (§7.2), and the body count came out one over. Confirmed by giving the arrived
    bodies 3 Health on purpose, which failed the same way every time.
    `_disarm_board` now sets every non-boss body to Health 1, beside the
    abilities and goal modes it already strips. Bosses keep theirs, since their
    phases are what a boss is.
  - `test_customization.gd::test_the_title_letters_tab_is_built_over_frames_not_in_the_click`
    failed about one run in ten with "Unexpected Errors: Parameter "t" is null"
    and no failed assertion. **A thread, not a seed**: the tab asks for its 609
    pictures on loader threads (`TitleLetters.request`) while the main thread
    builds tiles, and a tile for a big picture makes a texture of its own
    (`UITheme.smooth_copy`). The headless renderer's texture storage is not safe
    across threads, so one of the two came out null. Found with a 25-run stress
    loop of that one test, reading `/tmp/gut_last.log` for the engine's
    backtrace (`tools/gut.sh` prints only the summary). `request` now does
    nothing in a headless run, where there is no screen to keep smooth; 0 in 40
    after. An "Unexpected Errors" failure with every assertion passing is an
    ENGINE error during the test: read the full log before the test.
  - `test_collection.gd::test_every_event_cell_gets_its_art_and_it_is_kept_small`
    failed once in a full parallel run (4 Dec 2026) with the same "Parameter "t"
    is null" and "a grid picture is the shrunk copy" at 600 > 264, and passed 6
    of 6 alone. **The same thread race, in the Collection**: the Events tab asks
    a loader thread for each picture and shrinks it on the main thread
    (`_shrink_event_art`); the thread's texture came out empty, the shrink had
    no image to read and handed back the original. Two of these now, so the
    rule is general: **a headless run loads pictures where they are asked for,
    never on a thread** (`Collection._art_threads`, `TitleLetters.request`).
  - `test_items2.gd::test_the_chests_gold_is_one_total_over_them_and_skipping_keeps_it`
    failed once in CI at "and not again on each chest" and passed every local
    run. It asserted that no chest's text contains the word "gold", and the
    chests are ROLLED: **Dragon Fruit**'s own description is "Whenever you obtain
    any amount of gold". Found by grepping `data/items2.0/` for the word the
    assertion forbids. It now looks for the payout's words ("+3 gold") instead.
    An assertion that a word is ABSENT from a screen showing random content is
    only true until some content says the word.
  - `test_overworld2.gd::test_what_arriving_at_a_game_writes_is_filed_under_that_game`
    failed about one run in ten at "the arrival's reminder is not filed under
    the game left". **A name inside a name**: the test looked for "Twitch
    category → X" in the left game's lines with `contains`, and the run starts
    on a random game. Leaving **Cataclysm: Dark Days Ahead** for **Cataclysm**,
    the left game's own, correct reminder ("→ Cataclysm: Dark Days Ahead")
    contains "→ Cataclysm". Found in four runs of a stress loop that printed the
    matched line. The test now compares the whole reminder line; 0 in 12 after.
    Same family as Dragon Fruit's "gold" above: a substring test over text made
    from content is only as safe as the content's names.
  - `test_drawn_map.gd::test_the_map_draws_headless_without_errors` failed in CI
    with two engine errors, `Condition "indices.is_empty()" is true`, every
    assertion passing. **A small polygon far from the origin**: Godot
    triangulates `draw_colored_polygon` from its ABSOLUTE coordinates in 32-bit
    floats, and the road's 6 px arrowheads (`MapView` `_chevron`) are drawn
    for the whole road, most of it off screen — about 17,000 px out at the close
    zoom the test focuses on — where the rounding is as big as the triangle and
    its area comes out zero. Which ones land there depends on the random run.
    Caught in 3 of 60 runs of a parameterised stress test, with
    `Geometry2D.triangulate_polygon` checked in `_chevron` to print the
    refused triangles (printing every chevron and reading the line before the
    error misled: stdout and stderr are buffered separately). Arrowheads are now
    built round the origin and moved there with `draw_set_transform`
    (`_polygon_at`), the lines' arrowheads too; 0 in 120 after.
  - `test_character_log.gd::test_reporting_a_level_up_logs_it_against_the_game`
    went Pending ("nothing was chosen — the offering did not reach this case")
    in two full runs in a row, and never when run alone. **A resume left armed
    by an earlier FILE**: `test_card_system.gd`'s Nightmare save test calls
    `SaveSystem._apply_save_data`, which parks a resume for the next overworld
    to claim, and that file's `after_each` did not cancel it (`test_bags.gd`'s
    does). The next page built — this test's — resumed the parked run instead
    of dealing one, and had no offering. Found by running the two files
    together (`-gtest=a.gd,b.gd`): Pending every time, gone with
    `SaveSystem.cancel_pending_resume()` in `test_card_system.gd`'s
    `after_each`. A test that loads a save cleans up the resume, or the next
    file pays.
  - `test_round_tea_party.gd::test_picking_a_fight_costs_two_health_for_a_random_relic`
    failed now and then at "[5] expected to equal [3]". **A random reward that
    can undo the price**: the choice costs 2 Health and pays a RANDOM relic, and
    a handful heal on pickup (Blood Bag, Stigmata, Lunch, Mango, Alien Baby), so
    the Health it ended at was only usually 3. Found by listing the rollable
    relics whose pickup effects heal. The test now asserts the FIRST
    `hp_changed` (the price, taken before the relic) instead of where Health
    ends up.
  - `test_drawn_map.gd::test_every_rift_is_a_seam_between_its_two_games` failed
    in CI (PR #371) at "bowed, so it never reads as an influence line" with
    0.17 > 1.0. **A length in SCREEN pixels at the whole-map zoom**: the view
    opens on the whole drawn map, where a rift between two close games is a few
    pixels long, and the bow (at least `RIFT_BOWS[0]` of the chord) came to under
    a pixel. A probe over 40 runs found a 206-unit chord drawn 6.9px long bowing
    0.55px — the curve was right, the unit was wrong. The test now measures the
    bow in MAP units against the chord's own length.
  - `test_events2.gd::test_punch_off_is_staged_when_mecha_games_do_exist`
    failed once in a full run at "Punch Off should reach the board when mecha
    games exist" and passed alone. **Enough tries, usually**: it rolled 60
    arrivals at a dead end and expected Punch Off among them, but it is one
    Common of ten eligible there, and a probe of 200 × 60 rolls missed it once.
    The test now asks the gates (`EventSystem.blockers_for`, `_eligible_for`)
    rather than the dice; the draw is the shuffle bag's tests' business.
  - `test_overworld2.gd::test_scramble_rerolls_the_offering_and_spends_a_charge`
    failed once in a full run (22 Dec 2026) at "a spare neighbour means new
    games are drawn", with the same three games before and after. **A redraw is
    random**: Scramble re-deals from the node's neighbours, and with one spare
    (4 neighbours, 3 slots) it deals the same three about one time in four. The
    test now scrambles up to 8 times before calling the redraw stuck.
  - `test_freeze_loot.gd::test_ice_cube_reaches_the_bodies_the_picked_game_brought`
    failed once in a full run (30 Dec 2026) at "[0] expected to equal [1]". **Enough
    luck, usually**: 40 Luck is twenty rerolls, and a 20% roll misses all
    twenty-one of its goes 0.9% of the time (0.8^21). The file asks for 400 now,
    which misses never (0.8^201).
