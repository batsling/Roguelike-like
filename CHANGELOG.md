# Changelog

Newest first. This is the running narrative of what changed in the build and
why — it was the README's `## Recent changes` section until it grew to two
thirds of the README, at which point everyone reading the README to learn how
the project *works* was paying for it.

For how the project is laid out and how its systems fit together, see
[`README.md`](README.md); for the canonical spec of the current build, see
[`docs/games-first-redesign.md`](docs/games-first-redesign.md).

---

- **The test bot walks only routes that still exist (10 Dec 2026).** Session BH
  (Fracture 8, uses everything, seed 721000) spent games 44 to 74 of one run
  going back and forth between 20 Minutes Till Dawn and Blood Dungeon. Five of
  Blood Dungeon's six neighbours had been bashed, but the route badge
  (`Overworld2.steps_to_amulet`) measures the whole map, so it still read 3 hops
  through the bashed Spelunky Classic, and the bot took the nearest card nine
  times in ten. The badge is left as it is: it is the same distance the Amulet
  pressure is priced on (`GameLoop2.hops_to_amulet`), and its comment says bashing
  is meant not to move it. The bot now counts hops over the games still
  standing (`PlayBot._open_distances`). Test in `test_play_bot.gd`. A pick in the
  pack is now logged with its verb ("destroy", "copy its effect"), because
  session BI's 20 s freeze was filed only as "a pick of 42" after a chain of uses
  that could each have opened one.

- **The test bot keeps a save for its first six slow frames (10 Dec 2026).** A
  frame over 2 s was filed with no save, so one on the last run of a session
  could not be stood on again: the run was over and its autosave gone by the
  time anyone read the report (session BG, Retro Bat, seed 709024: The Book of
  Belial at game 37). Slow frames now keep `slow_NN.json`, six a session, from a
  budget of their own so they never take a crash's or a freeze's save
  (`BotReport.MAX_SLOW_SAVES`). Tests in `test_play_bot.gd`.

- **A press of a counted goal's `+` rebuilds the checklist once (10 Dec 2026).**
  The test bot's session BF (Batsaac, Fracture 6, seed 697001: 100 bodies on the
  board) filed ticks of Skeletal Bastion's "Defeat 3 skeletons with a ball" as
  2.3 s frames. Each press of `+` or `−` repaints the page, which rebuilds the
  checklist when the tally it shows is behind, and then the list rebuilt itself
  a second time from the same state (~200 ms with 100 bodies). It now rebuilds
  only when the page has not (`ReportChecklist._rebuild_if_behind`). A row
  answered or a goal armed still rebuilds every time. Two presses on a 100-body
  board: 1.7–1.9 s → 1.5–1.6 s; the rest is the page's own repaint, recorded in
  `docs/performance-backlog.md`. Test in `test_overworld2.gd`.

- **Losing Health on a run full of relics no longer freezes the game (10 Dec
  2026).** The test bot's session BD (Retro Bat, seed 673019: 3,600 relics, 60
  bodies on a 111x45 board) froze for 20 s playing a Question Mark Card. The
  pack's Pain took 1 Health twice, and 343 relics answer a Health lost: 139
  Piggy Banks pay Gold, which 108 Dragon Fruits answer, and 196 Fanny Packs drop
  loot. Each drop rolled its kind by walking the whole pack sixteen times (28 ms
  a drop) and scanned the board for a free square reading its height once a
  column. The kind weights are kept until the relics held change
  (`GameState._loot_kind_weights`), and every whole-board scan in `GameLoop2`
  reads the height once. One Health lost on BD's save: 10.5 s → 4.8 s, ending
  with the same Health, Max Health, Gold, pack and drops. Tests in
  `test_peglin_isaac_loot.gd` and `test_gameloop2.gd`; what is left is in
  `docs/performance-backlog.md`.

- **A use screen is no longer left waiting on an aim that was never armed (10
  Dec 2026).** The test bot's session BA (Batsaac, Fracture 2, seed 637014) had
  two use screens open on one Wand of Haste Monster. The first zap used it up,
  and the second then armed its aim on a wand that had left the pack. The board
  put that aim away as it armed it, in the same redraw, and said so before the
  page had noted which screen was waiting, so nobody heard. The screen hid itself
  to wait for a click on the board that could never come. Now the board will not
  arm an aim for a piece that is gone (`BattlefieldView.begin_loot_throw`), the
  page notes a waiting screen only when the board is still aiming
  (`Overworld2.begin_loot_throw`), and a screen whose piece is gone says "no
  longer in your pack" and closes, as it already did when the piece left
  mid-aim (`LootUseModal._arm_throw`, `_arm_aim`). Test in `test_overworld2.gd`.

- **A mine chain on a crowded board no longer freezes a game pick (10 Dec
  2026).** The test bot's session AY (Retro Bat, Fracture 5, seed 613003: 13,015
  relics, 515 Landmines, 1,044 Brimstone Bombs, 33 bodies on an 81x9 board)
  froze for 59–75 s picking a game. A body that found no room shoved another
  onto a mine; its Brimstone blast laid fire down its row and column, and 217
  mines went off in a chain. Every square of fire asked every body where it
  stood, and each answer read the board's size from the pack (a hash of 13,015
  relics) seven times. The deal chip, repainting on each of the chain's 1,889
  board changes, summed every relic's deal chance three times a paint. Now the
  board's width is one pack read (`GameState.grid_item_counts`), `entry_cells`
  reads each size once, fire reads it once a square (again after an effect, the
  only thing that can change it) and the shove planner once a plan; the deal
  chance is kept in the pack memo (`GameState.held_stat_bonus`). No rule moved:
  four spawns on AY's save end with the same board, tiles, Health, Gold and pack
  as before, in 1.1 s instead of 15.9 s. The pick is 12.8 s; what is left is
  recorded in `docs/performance-backlog.md`. Tests in `test_gameloop2.gd` (fire
  across a 14x14 board past 30 bodies with a 50,000-piece pack: 4.6 s → 0.13 s)
  and `test_deal_rooms.gd` (the share follows the pack; 1,000 asks 8.6 s →
  0.14 s).

- **A bomb or a push repaints the page once, not twice (10 Dec 2026).** The
  loop ends Bomb, Push and the frozen push by saying `loop_changed`, and the
  page repaints the moment it is said; the button's handler then repainted the
  whole page again. On the test bot's session AY (Retro Bat, Fracture 5, seed
  613003: 4,823 relics, 54 pieces of loot) a repaint is ~250 ms, and each bomb
  was a frame of over 2 s drawn. The handlers repaint now only when the loop's
  listener has not already done it this frame (`Overworld2._refresh_unless_painted`:
  held, owed or never painted, they repaint as before). A bomb on AY's save:
  550–670 ms → 240–480 ms headless. Test in `test_overworld2.gd` (the relic strip
  is built once for a bomb).

- **The reward table draws 48 pieces at most, and a crash with 4,095
  Duplicators is gone (10 Dec 2026).** The test bot's session AU (Batsaac,
  Fracture 6, seed 565019) held 4,095 Ultra Duplicators, so a Caffeine Pill
  taken off the haul came with 4,096 pills, all of them offered to the haul's
  table at once. The table drew a cell for every piece, twice (once for the
  offer, once when the chest it came from closed): about 400,000 controls in one
  frame. The engine's message queue ran out of room and the game crashed.
  The table now draws the first `LootDropModal.MAX_OFFER_CELLS` (48, sixteen rows
  of three) with a line under them, "+N more on the table: they move up as these
  are taken". Nothing about the table's rules moved: every piece is still on it,
  *Take* takes from all of them, and leaving counts them all. Test in
  `test_chest_loot.gd` (192 pills: 587 nodes drawn rather than 2,170).

- **A relic's pickup recomputes the pack in one walk, not two (10 Dec 2026).**
  Session AS (Batsaac, Fracture 1, seed 541006) froze for 20 s on a Calling
  Bell taken with 511 Ultra Duplicators held: 512 bells, each placing a curse and
  handing over three relics, so 1,537 relics taken one at a time into a pack
  growing from 1,521 to 5,102. Timing each step of those pickups put 29 s of the
  38 in the two recomputes each one runs, and half of each recompute was a
  second walk of the whole pack looking for the three relic kinds that switch a
  stat rule on (Paper Bag, Rock Bottom, Cricket's Head), which no relic in the
  catalogue is today. The first walk picks them out now, and a relic with no flat
  stat is not asked to copy its empty bonus list. The state after a Calling Bell,
  a Cauldron, a Padding and a Lucky Hat on AS's save was compared before and
  after: identical. Calling Bell 38–39 s → 26–27 s, Cauldron 2.1–2.3 s →
  1.4–1.5 s. The bell is still a freeze at that size: see
  `docs/performance-backlog.md`. Test in `test_items2.gd` (the three switches,
  which no test covered, are found among plain relics and multiply).

- **Bot: the two buttons that write into the project are never pressed (10
  Dec 2026).** The Radio's *Export song list* and Settings' tag *Export* write
  into `tools/` when the game runs from the project, which is where the bot runs.
  One pressed by a bot left a `tools/radio_import.json` in the checkout; a
  `tools/tag_edits.json` would have read as the owner's own tagging and been
  applied to the sheet. `PlayBot.NEVER_PRESS` names both buttons. Test in
  `test_play_bot.gd`, which builds both screens for real so a renamed button
  fails it.

- **A test that compared where loot landed now counts what was offered (10 Dec
  2026).** `test_potion_system.gd`'s check that six levels at once pay what six
  single ones do compared Rodney's pack after each, and failed now and then in a
  full run: which kinds the loot rolls are depends on what the profile has
  unlocked, and that moved between the two halves. It now counts the pieces
  offered (six), which is what a level pays.

- **Bot: a run of curses to place is progress, not a stuck page (10 Dec
  2026).** The bot answers what the page raises for at most 60 steps before it
  files "the page never went quiet". Session AT (Retro Bat, Fracture 2, seed
  553015) was handed more than 60 curses in a row, one modal each, and filed
  that while every step had closed a modal. A curse answered now gives its step
  back, up to `MAX_SETTLE_CURSES` (2,000), so a curse that came back forever is
  still filed. The game is unchanged. Test in `test_play_bot.gd` (70 curses are
  placed with no stuck finding).

- **A Calling Bell taken with 127 Ultra Duplicators froze the game (10 Dec
  2026).** The test bot's session AR (Rodney, Fracture 0, seed 529008) held 530
  relics, 127 of them Ultra Duplicators, and 167 pieces of loot in 45 bags
  joined by a Link Cable. It froze for 20 s taking from a chest. Taking each
  relic in turn on its save found four slow ones:

  | pickup | before | after |
  |---|---|---|
  | Calling Bell | 29–31 s | 4.8–5.8 s |
  | Mine-r Construction | 2.6 s | 0.11 s |
  | Philosopher's Stone, Runic Dome | ~0.46 s | ~0.06 s |

  Nothing a pickup does changed: the state after each (relics, pack, statuses,
  stats, Health, Gold, board, bodies) was compared field by field, before
  against after. What changed is how often the same answers are worked out:
  - *A relic taken no longer re-asks the pack.* The pack's statuses and the
    "this food is ready" check run when the pack itself moved, and the list of
    the pack's passives is kept until it does. A bell's 127 copies hand over
    384 relics, and each one used to redo all three.
  - *Each piece's food is worked out once a pack* (`LootPassives._pack_foods`).
    Under Link Cable every piece is beside every other, so the ready-food check
    asked every piece about every piece: 37 ms → 2.5 ms on AR's pack.
  - *The board's size is read once a question, not once a cell.* 128 Mine-r
    Constructions grew the board to 151x137, and seating the three bodies
    waiting off it checked about 100,000 cells, each asking the relics how big
    the board was: 2,987 → 98 ms.
  - Smaller ones: Link Cable's flag is answered from the pack memo, a one-cell
    piece's cells are its slot (laying out the pack 8.7 → 1.2 ms), and the
    relic recompute walks its sources once instead of six times.

  The bell's 5 s left is the rule as written: 640 relics, each recomputing a
  pack of up to 1,400, and 120 curses that really do change the pack
  (`docs/performance-backlog.md`). Tests in `test_loot_passives.gd` (a ready
  food says so once and a relic is not news again; a new run's piece holds its
  status up; a pack swapped for an equal one is answered with its own pieces; a
  food moved away stops counting) and `test_gameloop2.gd` (a lane scored with
  the stack worked out once scores as asked fresh; a body waiting off a board
  grown by forty copies walks on).

- **An Old Coin taken with 511 Ultra Duplicators froze the game (10 Dec 2026).**
  The test bot's session AS (Batsaac, Fracture 1, seed 541006) held 1,521
  relics, 511 of them Ultra Duplicators, and two Paddings. An Old Coin arrived
  as 512 copies, each paying its +6 Gold. Each gain of Gold re-added the
  whole pack's bonuses, because Padding's Max Health follows the purse, and
  each gain fired `gold_gained`, which asked every relic held whether it
  answers that hook. That froze for over 20 s while the process grew by 3 GB.
  Two changes, no rule changed:
  - A move of Gold reruns only the scaling pass (`_rescale_item_bonuses`).
    What is owned didn't change, so the flat bonuses kept from the last full
    pass still stand, and the answer is the one the full pass gives.
  - A hook asks only the relics with a trigger on it, kept in the pack memo
    until what is held changes (`_items_answering`). This speeds every hook in
    a big pack, not only this one.

  The same pickup on AS's save: 2,537 ms → 46 ms headless, and 5,293 ms →
  646 ms with the page built, with the same Gold, Max Health and Health at
  the end. Tests in `test_padding.gd` (a move of Gold lands where a full pass
  would; every Old Coin copy pays) and `test_items2.gd` (a relic answers a
  hook from when it is taken until it goes).

- **Potion of Raise Level under many Sacred Barks froze the game (10 Dec
  2026).** The test bot's session AP (Zagreus, Fracture 0, seed 505004) held 15
  Sacred Barks, so one Raise Level paid 32,768 levels. One at a time, each with
  its own achievement check, toast, chest toast and log line, the quaff froze
  for over 20 s; the bot drank three, and the session ran out of memory. Past 16
  levels the potion now pays them in one step (`GameState.grant_level_ups`):
  the same level, stats, chests and loot as that many single levels, one
  achievement check at the level reached, one toast, and one line on the potion
  screen ("You gain 32768 levels and reach level 32776"). Gold is still paid a
  level at a time, since Dragon Fruit counts every gain. The doubling itself is
  unchanged. One quaff on AP's save: 8.5 s → 3 ms. Tests in
  `test_potion_system.gd` hold the batch to what single levels pay, for each
  kind of payout.

- **The test bot no longer files a debt left standing (10 Dec 2026).** A Credit
  Card can leave the pack while you owe: A Note For Yourself takes a card, and a
  bin or a transmute can too. The debt stands until gold pays it down, as
  `GameState.set_gold` says. The bot compared gold with the allowance alone, so
  session AN (seed 481019, game 22) filed −6 Gold with no card left as a broken
  rule. It now files gold that FALLS past what a card allows, which is still
  never meant to happen. No change to the game.

- **Escaping the Amulet game won the run (10 Dec 2026).** The spec says a run is
  won by reaching and clearing the Amulet game, but `report()` treated ANY end of
  the Amulet game as clearing it, including an escape. So three logged lost runs
  and the Escape button won a run without beating the game. So did a Telepill or
  a Scroll of Teleportation used mid-game, since both walk you out the same way.
  Escaping the Amulet game is now an ordinary escape: the run goes on, the game
  is still the Amulet game, and you come back to clear it. The test bot found it:
  session AN (Basic, Fracture 0, seed 481000) "won" runs 2, 4, 10 and 12 by the
  Escape button, and runs 13 and 15 by a Telepill and a Scroll of Teleportation,
  which its row filed as "left" and "died". Half of the eight wins it counted were
  escapes, so bot win rates before this fix run high. Tests in `test_fracture.gd`
  (an escape and a teleport leave the run going; a completion still wins).
  - **The bot** stops using things once a run is over (`PlayBot._run_ended`). In
    run 13 it went on using its pack after the Telepill had ended the run. The
    use screen's driver found the run-over screen on top, pressed
    "⟳ Another run" and then Cancel, and the page left for the menu. In run 15
    it pressed "Begin" instead and played on in a new run inside the old row.

- **Millions of Luck, and a 48 Hour Energy under 22 Sacred Barks, froze the
  game (10 Dec 2026).** The test bot's session AH (Basic, Fracture 0, seed
  409003) held 22 Sacred Barks, which multiply a consumable's numbers by about
  4.2 million, and 22 Echo Chambers. Each Echo Chamber use replayed the last
  three pills, Luck Up among them. That left the run with 8.4 million Luck.
  Luck gives one extra roll per two points and keeps the best result, so every
  roll in the game looped about 4 million times: one rarity roll took 8.4 s, and
  the next haul froze long enough that the session ran out of memory. Two fixes,
  and neither changes the odds:
  - Past 256 extra rolls (`Stats.MAX_LOOPED_REROLLS`, Luck above 512), the best
    of the extra rolls is drawn in one step from its exact odds. This covers
    every roll Luck touches: a chance, a range, the rarity ladder. Below that,
    rolls loop as they always have, so an ordinary run rolls exactly as before,
    seeds included. There is no cap: a million Luck is still a million Luck.
  - The same replays sometimes rolled a 48 Hour Energy: 12.6 million single
    charges, each picking something in the pack and naming it. A relic, wand or
    weapon that refuses a charge is full, so once everything has refused, the
    rest of the charges land nowhere and the pill stops there
    (`PillSystem._charge`). With food in the pack, every charge still counts.
  The pill now takes 2 ms; it took up to 45 s.
- **Many Warped Tongs froze the game when you picked a game (10 Dec 2026).**
  The test bot's session AF (Batsaac, Fracture 1, seed 385006) held 511 Ultra Duplicators and took the
  Ominous Forge's Rummage three times. Each Rummage gives a Warped Tongs, so
  that came to 1,414 of them. Every Tongs upgrades a piece when a game is picked,
  and every upgrade told the whole game the pack had changed. Each of those
  notices worked out the 3,199-relic pack again, so picking a game froze for
  27 s. Upgrades made during a chain of item effects now send that notice once,
  when the chain is over (`GameState.note_pack_upgraded`). The pick takes 1.1 s.
  No rule changed: every Tongs still upgrades its piece.
- **A pile of Steam Sales broke the shop's prices (9 Dec 2026).** The test
  bot's session V held 31 Ultra Duplicators when it bought a Steam Sale, so it
  ended up with 32 of them. The shop works a price out exactly, as a fraction:
  every price cut multiplies the bottom of the fraction by 100. After 32 cuts
  that number no longer fits in the game's integers and wraps round to exactly
  0, so the shelf divided by zero. Before that point the top of the fraction had
  already overflowed into nonsense prices. Now the first five cuts are worked
  out exactly, as before, and any further cuts in floating point
  (`ShopSystem.discounted`). A price above 0 still never drops below 1, and a
  100% cut still makes it free. With 32 Steam Sales everything costs 1 gold.
- **Taking an item with many Ultra Duplicators crashed the game (9 Dec
  2026).** The test bot's session AB (Retro Bat, Fracture 3, seed 349002) had
  63 Duplicators when it took a Cauldron (5 potions on pickup) from the haul
  screen. All 64 Cauldrons offered their potions one at a time, and the haul
  screen redrew its whole table for each offer. The game froze for 20 s and then
  crashed: Godot's message queue overflowed. A Duplicator's copies now offer
  their loot together, in one go (`GameState._add_copies`). The same 369 potions
  land on the same table, and the pickup takes 0.8–1.3 s. The doubling is
  unchanged, as the owner asked.
- **A Dash from a big hub froze the page for a second and a half (9 Dec
  2026).** Four test-bot sessions in a row filed a slow Dash (2.2–4.2 s under
  the bot's load). A Dash lists every game connected to where you stand, and
  Slay the Spire is connected to 176. Each card decoded its cover on the spot,
  ~8 ms apiece, so opening that Dash took 1.5–1.8 s on an idle machine, and
  again whenever other screens had pushed those covers out of the cache. A list
  of more than 12 cards now loads its covers on a loader thread, the way the
  Collection's Games tab does: a cover already decoded goes straight in, and the
  rest show the loading tile until they arrive
  (`OfferingCards.SYNC_COVERS`). Opening it now takes 0.2 s, with the covers
  arriving over the next half-second to second and no frame over 145 ms. The
  ordinary three-to-five-card offering is drawn exactly as it was.
- **A pack with many bags slowed every screen to a crawl (9 Dec 2026).** The
  test bot's session P (seed 205008) played a 28-game run whose pack grew to
  103 pieces in 32 bags. By the end, picking a game took 27 s, the haul screen
  9 s, and a dash or a purchase 5–16 s. It looked like something leaking within
  the run, but replaying the save showed the slowness came with the pack. Laying
  the pack out (which piece sits in which slot) took 6.5 ms. The pack grid asked
  for it for every cell it drew, and each piece's hover card asked three more
  times, so one redraw of the pack took 7.7 s. With the loot window open, every
  refresh of the page redraws it. The layout is now worked out once and kept
  until the pack changes (`GameState.loot_layout`, keyed on the pieces and the
  bags). A piece's charge progress now reads only that piece's own passives,
  not the whole pack's (`LootPassives.kill_progress`). On the same save, picking
  a game went from 33 s to 0.9 s, the haul from 8.9 s to 0.84 s, and a dash from
  7.7 s to 0.28 s. No rule changed.
- **A use screen left open when the run died followed you into the next run
  (9 Dec 2026).** The test bot's session T (seed 253019, run 20) played a card
  that had to be aimed, and the card killed the run. The card's screen stayed
  open, hidden behind the run-over screen, waiting for a throw. The next run
  inherited it, and it still had no target. Now the run-over verdict closes any
  use left open: a card or potion screen, an aimed throw, an owned pick, the
  Smelter. A new run does the same, in case one got past the verdict
  (`Overworld2._dismiss_uses`). The card's screen is closed without saying it
  finished, since that would call the death a second time.
- **12,289 chests at once froze the haul for 43 seconds (9 Dec 2026).** The
  test bot's session S (seed 241006) stacked Sacred Barks until one report
  banked 12,289 chests. The haul screen rolled every one of them as it opened:
  43 s and 1.6 GB, and with three other sessions sharing the machine the bot
  was killed for lack of memory.
  The haul now rolls 20 at most (`Overworld2.CHEST_BATCH`). The rest stay
  banked and open 20 at a time once the haul closes, each batch opening the
  next. The same report now takes 1.1 s and 311 MB. No chest is lost and none
  is rolled differently; the doubling is as it was.
- **One Fruit Juice froze a very big run for 10 seconds (9 Dec 2026).** The
  test bot's session L (seed 193000, Fracture 0) grew a pack of 3,321 relics
  from 511 Ultra Duplicators, and one Fruit Juice froze the game for over 20 s
  under the bot (8–13 s measured on its save). Two loops each walked the whole
  pack once for every relic:
  - *Every Max Health gain walked the pack four times* (is there a Salt Shaker,
    a relic that scales off Max Health, a relic whose statuses wait on Health),
    ~1.8 ms a walk. A gold payout fires all 258 Dragon Fruits, and Echo Chamber
    replaying three loot paid out several times. The pack memo that answers
    those questions (`GameState._pack_memo`, 5 Dec) was only switched on around
    the Duplicator's copies. It is now always on, keyed on the inventory's hash:
    one gain went from 7.25 ms to 0.04 ms.
  - *A Charged Penny sized up every chargeable relic*, ~1,300 of them, and each
    one's charge cap asked `overcharge_uses()`, a walk of the whole pack. The
    Battery count is in the memo now, and so is Rejuvenation Rack's
    `heal_multiplier()`, which every heal asks. One Penny went from 930 ms to
    500 ms.
  The whole quaff is now 2.6–3.2 s on that save. What is left grows with the
  pack rather than with its square (`docs/performance-backlog.md`). No rule
  changed: the doubling and the copying are as they were.
  - *The memo holds the pack it answered from.* Godot hashes an object by its
    address. When a relic was taken out, freed and replaced by a new one in the
    same slot, the new one came back at the same address 200 times out of 200,
    and the pack hashed exactly as before. So the board-size cache pushed earlier
    today could have kept a grown board after its Mine-r Construction was
    swapped for something else. The memo now keeps a shallow copy of the pack
    (copy-on-write, 0.1 µs), so no relic in it can be freed while its answers
    stand. The board-size counts moved into the same memo. Tests in
    `test_mask_and_duplicator.gd` and `test_gameloop2.gd`, each failing every
    round without the held copy.

- **The test bot can walk the Collapse home (9 Dec 2026).** Across about 230
  runs the bot won 34 times, at Fractures 0 to 8, and never at 9 or 10. A
  session pinned to Fracture 10 died within five games every run. So Fracture
  10's Collapse (carrying the Amulet back to the start over a fractured road,
  `docs/fracture-design.md` §7) was never played end to end. `collapse=N` on
  the command line (`PlayBot.collapse_after`) turns each run round for home after
  N games, through the dev panel's way in (`Overworld2.begin_collapse_now`). It
  checks the Amulet is in hand and the start is the goal, and then the bot's
  steering, which aims at `GameState.goal_game_id()`, walks it home. A run that
  was turned round reports `home` or `died going home`. Test in
  `test_play_bot.gd`.
  - *A Collapse with nothing to fracture raised an engine error.* Called up
    at the start before anything was walked, the Collapse screen had no game to
    turn over, and still started its animation with nothing in it. Godot calls
    that an error the moment it runs. The screen now plays only the games that
    changed, and nothing when none did (`CollapseScreen._play`). An Amulet win
    always fractures at least the Amulet's own game, so only the dev panel (and
    now the bot's `collapse=1`) could reach it. Test in `test_fracture.gd`.

- **The checklist stops flickering between two widths (9 Dec 2026).** Found on
  the next round of bot sessions (seeds 121000–157000, each Godot held to one
  render thread). A crowded checklist is split into two columns and drawn at
  the 0.75 scale floor. When it is still too tall, its scroll shows a
  scrollbar, and that scrollbar takes 6 px of width. With less width the two
  columns split at a different row and came out SHORTER (444 instead of 458),
  short enough to fit. So the scrollbar went away, the width came back, and the
  list was too tall again. `ChecklistFlow`'s cap (5 Dec) had already stopped this
  from crashing the game, but it was still laying the list out 48 times a frame.
  The checklist's scroll now always reserves the scrollbar's width
  (`SCROLL_MODE_RESERVE`, the fix `ProofView`'s hosts already use), so the
  list's width no longer depends on its height. A short list's rows stop 6 px
  short of the panel's edge. `test_checklist_flow.gd` now plays the loop in a
  real ScrollContainer: AUTO loops and RESERVE settles. `test_overworld2.gd`
  pins the page's setting.
  - *Slow frames from running four sessions at once.* Software rendering
    (llvmpipe) spreads each frame over one thread per core. Four sessions on four
    cores ran the load average to 10, and every session reported a 3–7 s "slow
    frame" on its first goal. With `LP_NUM_THREADS=1` that went away. Timed
    alone, nothing the slow frames named was slow:
    - the first kill: under 0.5 s with its frames;
    - a Dash: under 0.3 s;
    - a Teleport: 0.7 s the first time (it escapes the game and arrives at
      another), then about 0.2 s.

- **Two freezes on very big runs, found by the test bot (9 Dec 2026).** Three
  more sessions (seeds 85000, 97000 and 109000; 54 runs, about 300 games) found
  two stalls. Both happened on the same run (97003, Fracture 1), 35 games deep with
  252 relics, 14 of them Sacred Barks.
  - *The Full Health pill froze the game for 145 seconds.* The run held 14
    Sacred Barks. A Bark DOUBLES what a piece of loot does per copy
    (`GameState.loot_multiplier`), so 14 of them multiply by 16,384. The pill's
    echo replays the last pill, and the last pill was Amnesia, whose `add_curse`
    then put 16,384 curse cards up, one placement screen each. A pill now adds no
    more curses than the pack has cells (`PillSystem._add_curses`). That's 0.5
    seconds on the saved run. The Barks still double everything else. Three
    loops that run once per unit grow the same way and are left for the owner
    to decide: a scroll's `spawn_enemy`, a potion's `gain_level` and a pill's
    `charge` with food in the pack. Past 62 Barks the multiplier overflows.
  - *Every enemy that walked on cost up to 430 ms.* Ranking the lanes for one
    spawn checks thousands of cells. Each check asked the board's size, and each
    ask walked the whole inventory three times, which is 252 relics on that run.
    A report whose Candy Bags rolled a boss stood for over 5 seconds. The board's
    two item counts are now kept under the inventory's own hash
    (`GameState._grid_item_counts`), so a spawn costs about 15 ms and the report
    about 1.2 s. Test in `test_gameloop2.gd`.
  - *Bot fixes.*
    - A curse that has nowhere to go (`LootDropModal.no_way_in`) closes its modal
      unplaced by design, and the bot no longer files that as a finding.
    - In the last 30 presses of a screen that will not settle, the bot prefers a
      way out (Back, Close, Cancel) to a way on. That stops it wandering the
      Tier List until it gives up.
    - It stops playing a game the run has already left, for example after a
      teleport (`PlayBot._moved_on`).

- **The test bot charges and swings weapons, and stops pressing nothing (9 Dec
  2026).** The owner asked for more bot runs to find issues. The first two
  sessions (seeds 61000 and 73000) showed three gaps in the bot itself:
  - *No weapon was ever swung.* A weapon charges only when its goal row on the
    checklist is ticked (`docs/loot-passives.md` §12). The bot ticked body goals,
    the level-up, and status, bonus and "or instead" rows, but never a weapon's
    row. So every weapon it carried stayed empty. The checklist now lists those
    rows (`ReportChecklist.weapon_checks`), and the bot ticks them. It also ticks
    the other rows it skipped: Poison's any-time rows, Freeze's every-game rows,
    event goals and a Mysterious Mask's level-ups (`PlayBot._tick_rows`). It
    ticks before it spends things, so a weapon the tick fills is swung in the
    same game. A tick that pays on the spot rebuilds the checklist, so the bot
    reads the lists again after each one. Ticking from a list read beforehand
    charged only the first of two weapons.
  - *It pressed a button that does nothing, about 2,000 times.* Every
    `ModalScaffold` modal puts a blank full-screen Button behind its panel to
    catch clicks. When the modal has no dismiss, it is wired to nothing. The bot
    counted it as a way forward, so on an empty weapon's screen (Cancel and a
    disabled Swing) it pressed it about 47 times before trying Cancel. A button
    nothing answers is now pressed only when it is all there is
    (`PlayBot._does_nothing`). That way a screen with no way out is still filed
    as one that would not close.
  - *It opened empty weapons.* An empty weapon's screen offers only Cancel, so
    each opening spent one of the eight uses a game allowed in the *use
    everything* style. The bot now opens a weapon only once it is full or can
    evolve.
  - *It filed the rating modal as a screen that would not close.* A click on a
    toggle button sends `toggled` and then `pressed`. The bot sent only
    `toggled`, and the rating modal's 1–10 are toggles that answer `pressed`. So
    no score was ever picked and Confirm stayed off. With "Maybe later" one
    button in eleven, about one opening in seventy ran out of presses first. The
    bot now clicks a toggle the way a mouse does.
  Tests in `test_play_bot.gd`.

- **Bag o' Glass, a weapon that lays Glass (6 Dec 2026).** Mewgenics' Bag o'
  Glass, the owner's request: "a weapon with the goal 'collect 10 shards'. It
  inflicts 1 stun and puts a glass tile to an adjacent square." In Mewgenics it
  is aimed at a tile next to the user, hits there, and spawns Glass on it. Here
  the squares next to you are the front column. So the weapon aims at one square
  of the front column, gives the enemy there 1 Stun, and lays the Glass tile on
  that square. Glass laid under an enemy cuts it on the spot (+1 Bleed). Glass
  laid on an empty square waits for whoever walks in. It lies on top of Fire,
  Ice or Web. Uncommon (the wiki's rarity), 1x1, 3 charges, tagged `glass`, with
  the wiki's own picture rendered at 800 px. Its 5% chance to break on use in
  Mewgenics is not carried over.
  - *Weapons can lay tiles now.* The weapons sheet's Effect cell learned
    `tile <id>` (`WeaponData.tile`), any tile in `data/tiles2.0/`. It is laid on
    every square the swing covers, after the Stun and the statuses and before any
    push. The weapon's card and the log both say so.
  `docs/loot-passives.md` §12, spec §17, `tools/oneshots/_bag_o_glass_setup.py`,
  tests in `test_glass_tile.gd`.

- **Bleed stuns instead of killing (6 Dec 2026).** The owner: "let's have it not
  kill, but stun 1". Bleed on an enemy still rolls a 50% coin flip per stack each
  time the enemy attacks. A flip that lands used to deal it 1 damage, and since
  nearly every enemy has 1 Health, that killed it. Now each flip that lands gives
  it 1 Stun and deals no damage, so it loses its next turn and stays on the board.
  The sheet's Combat text reads "50% chance to be Stunned 1 when attacking". The
  generator learned `recoil_stun` (`StatusData.recoil_stun`). Clearing Bleed off
  an enemy still pays its chest reward, as before.
  - *The Stun clock fix that came with it.* Turn-measured statuses wear at the end
    of the enemy turn. A Stun laid on an enemy after it had already acted that
    turn wore off that same evening, before it had cost anything. That covers a
    Stun from Bleed on its swing, or from a Web it stepped into. A Stun now wears
    only on an enemy that sat the turn out (`_wear_statuses`'s `sat_out`), so it
    always costs the next turn. This also fixes Webs stepped into during the
    enemy turn, which had been doing nothing.
  Spec §13.2 and §17, `docs/turn-order.md` §3 step c and §7 step 6,
  `tools/oneshots/_bleed_stuns.py`, tests in `test_statuses.gd` and
  `test_glass_tile.gd`.

- **Glass on top, and shoves count as attacks (6 Dec 2026).** Two follow-ups the
  owner asked for.
  - *Glass lies on top of Ice and Fire* ("it should work on top of both ice and
    fire"). The `tiles` sheet has a new `Layer` column. Blank is the ground (Fire,
    Web and Ice, which replace or cancel each other as before). `Top` lies over
    the ground and leaves it there, and both work (`GameLoop2.tiles_top`,
    `top_tile_at`, `tiles_on`). An enemy walking into glass on fire takes a Burn
    and a Bleed. One sliding over glass-covered ice takes a Freeze and a Bleed
    for every square. A burning enemy melts the ice under the glass and is still
    cut, and fire laid on that ice cancels it but leaves the glass. Each tile
    keeps its own clock. The top layer is saved, restored by Undo and cleared by
    a reset. It is drawn over the ground's strip, and the square's card adds
    "Glass on top." with Glass's own lines and clock.
  - *A shove into you is an attack* ("pushes should also count as attacks, so
    when it's clogged and the enemy pushes the other to attack those should make
    bleed"). When a full board shoves a lane into you (§7.3a), the front enemy's
    swing now costs it what any swing does. Its Bleed is rolled, a stack wears
    off, and the glass it swung from cuts it. Riders still don't ride a crash.
    `docs/turn-order.md` §7 step 8, which CI now checks.
  Spec §7.3a and §17, `tools/oneshots/_glass_on_top.py`, tests in
  `test_glass_tile.gd`.

- **The Glass tile (6 Dec 2026).** Mewgenics' Glass Tile. The owner picked it
  after a comparison of glass tiles from other games: Noita, Enter the Gungeon,
  Fear & Hunger and Mewgenics' own Floating Glass, all drawn on the real board.
  An enemy that walks onto glass gains 1 Bleed, and so does one that attacks while
  standing on it. It lasts 3 games, as Fire does. Attacking needed a new tile
  trigger, `enemy_attacks` (`GameLoop2._fire_attack_cells`). Its stack lands after
  the swing's own Bleed has been rolled and worn, so it counts for the next swing:
  a body fighting from glass carries one Bleed into each swing and never rolls
  twice. It is drawn as Fire is, over the enemy. The tile strip now stands every
  picture on the square's bottom edge instead of centring it in the strip
  (`BattlefieldView.strip_art_rect`). The owner asked that glass touch the bottom,
  not sit in the middle. Nothing lays glass yet. Spec §17, `docs/turn-order.md` §3a
  and §7 step 6′, `tools/oneshots/_glass_tile_setup.py`, tests
  `test_glass_tile.gd`.

- **Golden pills, the Coven and the Battery (6 Dec 2026).** Three things the
  owner asked for in one message, each with its questions answered first.
  - *Golden pills* (The Binding of Isaac). Each time you take one it does a random
    pill's effect, rolled from all ten (Isaac draws from the pills outside the
    run's pool, and here every run deals all ten a colour, so that pool would be
    empty). A golden horse pill does the horse dose. It stays in your pack, with a
    1-in-10 chance to be used up each time, and it teaches no colour. Isaac's odds:
    0.7% of pill drops are golden and 0.06% golden horse (`PillSystem.GOLDEN_*`).
    Lucky Foot still turns a bad roll good. A loose golden pill used straight from
    the reward table is spent, the way a loose wand is. The manual has a Pills
    section now. Tests in `test_pill_system.gd`.
  - *The Coven* (Mewgenics). A High-tier 3x3 Strategy enemy, two bodies deep.
    Phase 1 is the Coven ("Summon a demon"). Its new ability, **Transformation
    Ritual (3)**, makes it the Tormentor at the end of its third turn, on the same
    squares at whole Health. The Tormentor's goal is "Ally yourself with a devil"
    and it carries **Devour Whole** (the owner: "Give it devour then"). The ritual
    counts the turns the body took, so a stunned turn doesn't count. A Coven
    killed first is simply dead and no Tormentor comes. The `enemies` sheet gained
    `Phases` and `Phase Names`, and its `Ability` cell can be split by phase
    (`Transformation Ritual (3)/Devour Whole`, `GoalEnemyData.phase_abilities`).
    Every screen that names a body asks `GameLoop2.entry_name`: the hover, the
    card, the report, the graveyard (which now remembers the phase a body died
    as) and the OBS overlay. The hover counts the ritual down in words. Its `Tag`
    is left blank for the owner: the wiki types it Humanoid and Tumor, and the
    sheet has no tag for either. `docs/turn-order.md` §3 step d, spec §7.6, tests
    in `test_enemy_abilities.gd`.
  - *The Battery* (The Binding of Isaac: Rebirth). An Uncommon relic tagged
    `battery`. Anything that runs on Charge can be charged past full by one more
    use's worth, and two Batteries hold two more: a relic's whole bar, a wand's
    one charge, a weapon's whole swing. A use takes one use's worth off, not
    everything, so an overcharged relic is still ready after firing. The pack's
    button says `Use ×2` / `Swing ×2`. A Battery that leaves takes back what it
    was holding (`GameState._trim_overcharge`). `docs/loot-passives.md` §23,
    tests in `test_battery.gd`.

- **Two things CI caught before the pull request (5 Dec 2026).**
  - *An event's fit ran on a closed event.* The check added this morning, which
    fails a run on any error outside a test, went red in CI on both pushes since:
    `EventModal2._fit_now` asked for the window size on an event no longer in the
    tree. A test resumed on the same frame signal the fit was waiting for, closed
    the event and ended. GUT took the test node out of the tree, and the fit (next
    in line on that signal) ran on an event queued for deletion. The fit now does
    nothing once its event is out of the tree, which also covers a player closing
    an event on the frame its fit was due. `test_deal_rooms.gd` hosts its event on
    a node that is freed with the test. The check prints four frames of the call
    chain now, not one, because one frame said where and not why.
  - *Echo Form copied the piece that handed it over.* `LootSystem._spend` read
    Echo Form's owed copies after the piece resolved. When Shrug it Off's random
    card came up Echo Form (about one use in fifty), the Shrug ran twice: 6
    Shields for 3, an intermittent in `test_players.gd`. In the game this could
    not happen, because a card handed over waits on the drop screen until the use
    is over. With nothing listening for the offer (headless), it landed mid-use.
    The copies are counted before the piece resolves now, so both agree: what you
    held when you used the piece owes them. Test in `test_card_system.gd`, which
    fails without the fix.

- **A pick for several asks HOW MANY of an identical thing (5 Dec 2026).** The
  owner asked for a number selector for the case where the player is asked to
  pick several items and holds more than one of the same item, whether or not
  that case comes up yet. It came up in three places, and a fourth was waiting:
  - *Relics in the strip.* Identical relics already shared one ×N tile, but a pick
    split the stack back into a tile per copy: 40 Lunches, 40 tiles. Now the stack
    stays one tile. A pick for one takes any copy with a click. A pick for several
    puts a "-  2  +" above the stack where a Use button would sit (`CountStepper`,
    `OwnedPick.set_count`), and a click on the tile adds one, or puts them all
    back once no more fit. No card asks for several relics today, so this is the
    case that was waiting.
  - *The list pickers.* Remove Curse listed three Injuries as three rows, an
    evolution's "Choose 2 to use" listed every Duplicator, and the destroy grid
    shown on the reward screen listed every copy. Each draws identical things as
    one row now, "Injury ×3", with how many beside it (`LootUseModal._tally`).
    The count on every row stops where the total would.
  - *What counts as identical* is `PackStrip.identical_key`. For relics it is the
    strip's stacking rule. For pack pieces it is every field except where the
    piece sits, and never a weapon, since each carries its own uid and roll.
  - The pack keeps one click per piece. Two copies there differ by where they sit,
    because of the neighbour rules, so which one you click is part of the answer.
  - The answer is unchanged: the copies themselves, the first `n` of each set, so
    nothing that opens a pick had to change. Tests in `test_count_picks.gd`.

- **Three things the session's review found to tighten (5 Dec 2026).** The owner
  asked for all of them:
  - *An error raised outside any test fails the run.* GUT fails a test for an
    error raised while it runs, and only then. A teardown, a deferred call landing
    between tests, or a freed screen still on a signal is filed under no test, and
    the totals stay green. That is how the closed map's `get_viewport()` on null
    reached the branch beside 4,005 passing tests. `test/post_run_hook.gd` (GUT's
    post-run hook, wired in `.gutconfig.json` and in `tools/gut.sh`'s one-file
    runs) prints each with the script line that raised it, and the owner chose to
    fail the run on any. The full suite has none today. A known, harmless one goes
    in the hook's `IGNORED` list with its reason.
  - *The two memos added for the 92-body freezes check themselves in debug
    builds.* Each trusts that nothing it remembers changes while it is held:
    `GameState._pack_memo` for one batch of pickups, `GameLoop2.hold_auras` for
    one repaint. A change that broke that would show as a wrong number, not an
    error. Now, when the batch or the hold ends, a debug build works the answers
    out again, once, and `push_error`s any that differ. That is free, since it
    happens once per hold, and it is also a test failure. Tests in
    `test_mask_and_duplicator.gd` and `test_enemy_abilities.gd` (a swap mid-batch
    and an aura granted mid-hold are reported; an untouched batch or hold is
    quiet).
  - *The report checklist builds ~10% faster on a crowded board* (92 bodies:
    342 → 305 ms median). The tick box and the finish flag were drawn into a new
    Image on every row. They are now one texture per look (`UITheme.check_icon`,
    `finish_flag`). A status's hover card is composed once per build, not once per
    body that has it (`ReportChecklist._status_card`). The rest is node count:
    ~2,900 nodes for 301 rows. 196 of those rows are clause rows, mostly one
    clause repeated under every body. `docs/performance-backlog.md` has the
    numbers and the two ways on from here.
  - The `verify` skill gained a recipe for the loot window and a drop offer, and
    one for timing a screen on a bot's saved run, with the three things that
    spoiled a measurement this session.

- **An upgrade's +X is coloured in the piece's name: green up, red down (5 Dec
  2026).** The owner asked for upgraded and downgraded items to show a green plus
  or a red minus. Weapons and attacks already wore their +X twice: in the name
  ("Wooden Sword +2") and on a chip in the art's top-left corner, light blue for
  every plus and grey once a curse was lifted. Moving the colour onto the chip and
  giving relics a matching pip was tried first. The owner then took both out (no
  rule upgrades a relic today) and had the colour put in the name instead. Now the
  "+2" on a tile is green, a "-1" red (cursed or not; the hover says which), and an
  unidentified roll's "+?" or "+1?" light blue, since it could be either
  (`LootGrid.name_plus`). The number is its own label beside the name
  (`LootGrid.name_row`), sized each time the cell is (`_fit_name_row`), so in a
  narrow cell the ellipsis cuts the name, "Lightning Ri… -2", and never the number.
  That was the only reason the chip existed. The drop modal's line under a single
  offer colours it the same way. Everything the chip's tooltip said (this game
  only, cursed, downgraded, unknown) was already in the hover. Tests in
  `test_weapons.gd` (each colour, nothing on the art, and a long name cut before
  its number) and `test_loot_upgrade.gd`.

- **Identical relics stack in the strip with a ×N count (5 Dec 2026).** The owner
  asked whether several of the same item show as new ones; they showed as one tile
  each, so a run with five Lunches had five identical Lunch tiles, and the bot's
  Duplicator run had 3,226 — half a second to rebuild on every repaint, a quarter
  more to lay out. Now identical copies share one tile, with "×5" in a pip in its
  top-right corner and "×5 held" in its hover (`PackStrip.stacks`,
  `PackStrip.count_badge`). Every copy is still its own item; this is only how
  the strip draws them. A copy with something of its own to show stays alone: a
  Use button or a charge bar (each is fired and charged on its own), a counter
  (each counts on its own), an upgrade or a downgrade. A stack of Paddings wears
  its "+4" worth in the bottom-right as before. While a pick is choosing relics, a
  stack holding one it can take spreads back out to a tile per copy. On the
  3,226-item save: 116 tiles, built in 51 ms (from 484) and laid out in 21 ms
  (from 248). Tests in `test_items2.gd` (what stacks, in what order, and what
  never does) and `test_overworld2.gd` (one token with ×3 and its hover; a pick
  spreads its stack out).

- **Two freezes from the old-rates bot runs: 255 Ultra Duplicators, and a 48 Hour
  Energy on a 92-body board (5 Dec 2026).** Both were long runs that grew past what
  the code assumed, and both are fixed without changing what anything does.
  - **Ultra Duplicator's copies arrive in one pass.** The owner kept the
    compounding (a Duplicator picked up while holding N arrives with N copies), and
    one run reached 255 of them and a pack of 3,226 items. Every copy went through
    `add_item` on its own — the whole pack's bonuses added up twice per copy, a
    History line, an overlay note and an achievement check per copy — so a pickup
    took 2.4–5 s and a chest froze for over 20. Now `GameState._add_copies` puts
    every copy in the pack, adds the bonuses up once, then pays each copy's held
    statuses and pickup effects in that order (so all the copies' Max Health is in
    before any of their healing lands, which only ever leaves room for it). One
    History line says what they brought ("Ultra Duplicator: an extra Lunch x255!
    +510 Health, +510 Max Health"), one `item_acquired` carries their number
    (`ctx.copies`), and the pack says it changed once. The copies' pickups also
    share one look at the pack (`_pack_memo`): every Lunch asked the 3,500 items
    whether a Salt Shaker, a Max Health scaler or a conditional relic was held, 5.5
    ms a copy. And `set_max_hp` re-adds the pack's bonuses only when a held relic
    scales off Max Health, as `set_gold` already did for Gold. Lunch at 255 copies:
    5,085 ms → 57 ms.
  - **A pill that changes the pack no longer re-lays it out per piece.** The bot
    froze for 20 s pressing "Take Pill →" on a 48 Hour Energy, in a pack of 52
    pieces in 20 bags beside a board of 92 bodies. Every change to the pack asks
    each piece whether a move made its food ready, and that question laid the whole
    pack out once for every passive row — 18 ms a piece, 0.9 s a change — and the
    pill's charges changed the pack 18 times. `LootPassives.kill_progress` lays it
    out once, and `GameState._note_ready_foods` hands the layout in for every piece
    (905 ms → 2.5 ms).
  - **A repaint of a crowded board reads the Bolster auras once.** Every body's
    statuses include the auras of every other body, worked out on read so a dead
    Bishop's Dexterity goes with it — which made reading the board O(n²), 14 ms a
    pass at 92 bodies and a dozen passes a repaint. The page's repaint, the board's
    paint and the checklist's builds now hold the auras for their length
    (`GameLoop2.hold_auras`); the turn, a spawn, a re-roll and every test still
    derive them fresh, and a board that changes size inside a hold is read again.
    `AbilityData.first_spec` keeps which op each ability declares, so asking a body
    whether it carries an op is a lookup. A repaint at 92 bodies: 269 → 129 ms. The
    48 Hour Energy as a whole: 18 s → 0.65 s.
  Still slow at 92 bodies, and noted in `docs/performance-backlog.md` §8: the
  report checklist rebuilds its 300 rows (~0.7 s with the layout) whenever its
  signature moves. Tests: `test_mask_and_duplicator.gd` (every copy pays, one
  change to the pack, one line, a Salt Shaker on every copy, a pack that changes
  mid-batch), `test_loot_passives.gd` (every piece's progress the same asked at
  once) and `test_enemy_abilities.gd` (a held read sees the same auras and lets
  go after).

- **A checklist that cannot settle no longer crashes the game (5 Dec 2026).** The
  test bot, playing 40 runs on the new win rates, crashed the game on run 9 just
  after escaping a game it had been teleported off: "Message queue out of
  memory", then a segfault inside `ChecklistFlow._layout`. The checklist's height
  follows its width (a wrapped goal), and its width is decided from its height by
  what is around it — the page's fit, the scroll it sits in, the scrollbars those
  raise. Each of them answers the others through a deferred call, and Godot runs
  every deferred call queued during a flush in that same flush, so a set of
  answers that never agrees is a frame that never ends; the queue grows until
  Godot runs out of room for it. `ChecklistFlow` now lays itself out at most
  `LAYOUTS_PER_FRAME` (48) times a frame — an ordinary frame takes under ten —
  and leaves the rest for the next one, so a loop that crashed the game costs a
  frame's work instead, and the first time it happens it pushes an error naming
  its last few layouts (width, columns, height). Which arrangement of the page
  started the loop is NOT known yet: the bot's runs are not exact replays of a
  seed, four more sessions (about 150 runs) did not meet it again, and a sweep of
  board sizes, windows, teleports and escapes did not either. The error is how it
  will be found: the bot files it as a serious finding and keeps the run's save
  beside it. `test_checklist_flow.gd` builds a list that cannot settle (rows
  shorter when narrower, a parent that narrows a list too tall for it) and
  without the cap reproduces the crash exactly.
  Smaller things from the same sessions. **The bot presses only what a
  modal leaves clickable** (`PlayBot._clickable_root`): it pressed the game
  card's ★ Rate through the rating modal's dim, stacked a second modal on the
  first and filed "a screen would not close" against a state no player can
  reach. **It never presses "Main menu"** either: a run that ended in the middle
  of a use screen put the run-over screen on top, and the bot pressed its way
  out of the run and filed that against the page. And
  **`test_loot_upgrade.gd`'s downgraded Shrug it Off** failed in one shard of a
  full run: the random card it deals can be After Image, which pays a
  Shield on the same play — the third test that pair has caught
  (`docs/test-flakes.md`).

- **The real win for games whose achievements never say "beat the game", the
  easiest one where there is none, and a `Win Note` column (5 Dec 2026).** The
  owner: "For the ones that don't explicitly say beat a game generally and are
  more specific can you do more research on it. Or use the lowest "win as x"
  thing", then "Easiest one and then add a note column for it". Three changes,
  and 518 games now have a figure where 286 did:
  - **147 researched wins** in a new `research/win_achievements.csv`: the
    achievement that IS the win for a game that names it only by its last boss,
    its last place or its ending (Dead Cells' "Beat the Hand of the King" 40.4%,
    Nuclear Throne's "Defeat the Nuclear Throne" 20.7%, Inscryption's "Complete
    the finale" 41.0%, Streets of Rogue's "Complete Mayor Village" 25.6%), each
    with its kind, its source and the words that settle it. Every one of the 296
    such games with a wiki had its wiki searched for "final boss", "last boss",
    "true ending" and "credits" and its achievement list read in order; the rest
    from the list alone. A game whose achievements could not settle which boss is
    last was left alone (Moon Hunters, Rogue Legacy 2). The rule-of-thumb is the
    end most players reach (Returnal's Ophion, where the credits roll, not Act 3),
    the most common copy where each hero has one, and never an easy mode.
  - **The easiest win when there is no plain one**: the highest share, whatever
    its condition. The 97 whose easiest win is under a strict condition (Haque's
    "with every class") were `to check` and off the sheet; they are written now,
    since the owner chose the easiest win over none. `to check` is left for the 8
    guesses (the last of a numbered series of acts, a "Victory" that wins one
    match).
  - **`games` M `Win Note`**: what the figure is, blank for a plain win —
    `No plain win; the easiest is "Ruby": Beat the game with the Ironclad`,
    `The final boss: "Do No Evil": Defeat the One Who Waits`. It reaches the game
    as `GameData.win_note`.
  The rule itself learned "Win the Final Battle", "Complete the final mission",
  "Complete the finale", "Watched the ending credits" and "The final boss has been
  defeated", and stopped reading 20 Minutes Till Dawn's "Survive the full 20
  minutes" as a strict condition (the 20 is the game's length).

- **Every Steam game's win rate, with its proof, on the games sheet (5 Dec 2026).**
  The owner asked whether a game's difficulty could be looked up somewhere, then:
  "Do this research pass and then give each game on the excel sheet two new
  columns for the win percentage and then the proof link". Steam's public
  achievement pages give every achievement's share of the game's owners, and an
  achievement that means winning the whole game is a lower bound on "has ever
  won" — so `tools/win_rate_research.py` (the tenth research kind,
  `docs/research.md` §6.9) read all 731 Steam games' pages, judged each
  achievement and wrote the highest win into `games` K **`Win %`** and L **`Win
  Proof`** (a link to the page). 286 games have a figure: Balatro 71.4, Slay the
  Spire 56.0, Risk of Rain 2 52.1, Into the Breach 49.1, Hades 46.6, Noita 10.1,
  Caves of Qud 2.0. 143 more are `to check`, which reach the sheet only with the
  owner's `yes` in `Research.xlsx`'s new `win rates` sheet: 127 whose best win is
  under a strict condition (Haque's "with every class", 0.8%), 11 guessed from the
  last of a numbered series of acts (Returnal's "Finish Act 3"), and 5 whose name
  says Victory over a description of one fight. 260 have achievements but none
  that says winning (often a boss's name: Dead Cells, Cult of the Lamb), 42 have
  none, and the 290 games with no Steam page (most Traditional games) have none.
  Reading through the picks found false wins the first rules took, and each is
  now a rule: a minigame (Cult of the Lamb's "Win a game of Knucklebones"), a
  sports match ("Win an elite game with the mercy rule"), a part ("Clear the Upper
  Story"), something else that earns it too ("Play three runs or beat the game"),
  and "game" inside a bigger noun ("a Steamy Games poster collection"). The owner
  corrects a row by overwriting its figure in that sheet; the next run keeps it.
  The writing is `_xlsx_surgery` (cells, then the table, filter and sort range
  widened to L, the dimension, spans and 286 hyperlinks by hand): only the games
  sheet, its links and its table change, and all nine charts stay. It reaches the
  game as `GameData.win_rate` / `win_proof` (`import-games-godot.py` reads K and
  L), and **the test bot reads it**: a non-Traditional game with a figure is
  beaten 50% of the time at the chart's lowest and 95% at its highest, by RANK,
  not by the figure itself (which counts every owner, including those who played
  ten minutes); one with none plays like the middle. Traditional games stay at
  3%. `research.py new` runs it over newly added games.

- **The test bot plays the way the owner said it should (5 Dec 2026).** Asked how
  it should play, the owner answered four questions, and each answer is now a rule
  in `scripts/dev/PlayBot.gd`, written up at its top:
  WHO PLAYS: every player × character pair in turn and every Fracture 0–10 in turn
  (it was a random pair, and Fracture 0 three runs in four). The run's seed is its
  place in both cycles, so a seed always plays the same setup and two sessions on
  different seeds start in different places; the player changes every run and the
  character every third (the first try had it the other way round, and its first
  12-run session was 12 runs of Retro Bat); 36 pairs against 11 Fractures meet
  every combination within 396 runs. The Bot tab has a drop-down for each, plus the
  style, and the command line takes `player=`, `character=`, `fracture=`, `style=`.
  WHERE: the card nearest the Amulet nine times in ten (was six).
  EACH GAME: "traditional games should usually almost never win, but are usually
  easier to do goals in" — a Traditional game is beaten 3% of the time (its escape
  opens after one lost run, so the rest cost about one) and ticks its goals from
  up to six coin flips at 85%, and its level-up and status rows more often; any
  other game is still beaten 80% of the time.
  USING THINGS: a style rolled per run. *Use everything* spends every verb on every
  offering, every bomb and push on a body, every usable piece of loot and every
  active item each game, buys whatever it can pay for (debt and Health prices
  included) and rerolls for more, bombs half the shops it may and takes every
  chest and drop — to reach rare interactions fast. *Sensible* heals when Health
  is at or under 40% (a piece or an active item whose use gives Health back,
  `_heals`), buys one item and one piece at most out of its own gold, healing
  first when low, keeps its bombs for bosses and never bombs a shop, and reaches
  for a scramble or a Dash only when no card gets it nearer the Amulet. The run
  table in `report.md` gains a style column, and its header names any pin.
  ITS FIRST SESSION FOUND A BUG (12 runs, 66 games, seed 7000). Playing *use
  everything* at a rift game whose one neighbour was Hack, with a free Rift Key
  card also on offer, it bashed Hack (allowed: the rift card is still a way on)
  and then Dashed — and a Dash lists only connected games that are neither bashed
  nor rifts, so it opened an EMPTY list with the rift card put away behind it until
  Cancel. `Overworld2.dash` now refuses, and says so, when there is nothing left
  for it to list (`dash_total`), keeping the charge; and the bot, should it ever
  meet an empty Dash list again, files it and cancels the Dash, as a player would,
  instead of standing on it until the run is called stuck. Its two slow frames were
  the machine under load.
  The owner also asked whether a game's difficulty can be looked up somewhere:
  Steam publishes, per game, the share of players who earned each achievement, so
  a game's "win a run" achievement gives the share of its players who ever won
  (Balatro 71%, Hades 47%, Caves of Qud 2%). Not wired in yet: which achievement
  means "won" has to be picked per game.

- **A test bot in the game that plays runs by itself and writes down what broke (4 Dec 2026).**
  The owner asked for "a dev test mode version of the bot … that plays the game in
  order to find bugs, issues, or crashes", like the one Tyler Glaiel describes for
  Mewgenics. The bot that played the earlier bug-hunting sessions lived in a local
  test scene; this is that bot made part of the game. Dev panel (`` ` ``) → **Bot**:
  a number of runs, a seed (blank for a fresh one), Fast or Watch (a beat between
  steps, to follow it), Start. Or unattended: `godot --path . -- --bot runs=50
  seed=1000 quit`, which exits 1 when anything serious was found.
  IT PLAYS THROUGH THE GAME'S OWN DOORS (`scripts/dev/PlayBot.gd`): a run starts the
  way the menu starts one, every choice goes through the page's API or a button
  on whatever screen is up, a camp leaves for the menu as a camp does and the run
  comes back through the menu's own Continue. It plays on a profile of its own
  ("Test Bot", emptied first and removed after), so a player's saves, stats and
  unlocks are never touched; while it plays, nothing can launch a real game or
  open a page (`GameData._bot_playing`), since it presses buttons it does not
  know.
  WHAT IT WRITES DOWN (`scripts/dev/BotReport.gd`, `user://bot_reports/<session>/`):
  every engine and script error, caught through a Godot `Logger` with the script
  backtrace; a page that stops moving or a screen that will not close; a rule of
  the run broken (a counter below 0, Health over Max Health, Gold under a Credit
  Card's limit, a run going on with no Health and no Shields, two bodies with one
  id, a hole in the pack); a frame over two seconds; the node count climbing from
  run to run. Findings are GROUPED by where they happen, each with the seed it
  first happened on, what the bot was doing, the 14 steps before it and a
  screenshot; run i plays seed + i and the bot's own choices come from that seed.
  Every step is flushed to
  `actions.log` as it is taken, and a session the game did not survive leaves a
  marker the next boot turns into `CRASH.md` (the last steps and the tail of the
  engine's log of that session) — and uses to put the player's profile back.
  A FROZEN GAME IS WRITTEN DOWN TOO. A watchdog thread watches the main thread's
  frames; one that has not ended for 20 s is filed as a hang, with what the bot was
  doing and the run as it was last saved (`last_save.json`), and an unattended
  session stuck for two minutes writes its report and ends itself rather than
  sitting there. Every serious finding keeps the autosave as it stood the first
  time it happened (`save_01.json`, …), and the Bot tab's **Play a finding again**
  loads one straight into the run, so a finding is looked at in the state that
  made it rather than replayed and hoped for — a seed only USUALLY replays, since
  a run also rolls off the profile's lifetime stats (rift tallies, recent starts).
  ITS FIRST SESSIONS (about 120 runs) FOUND:
  - **A run stranded on a game with no roads out**, for good (seed 3207). The
    Void's free rift card — and a Rift Key's card — is an off-map game that only
    becomes reachable when picking the card lays its rift. The save kept a card's
    game, slot and enemy and dropped `rift_key` / `free_rift`, so after a camp and
    Continue the rift card came back an ordinary card: picking it travelled onto
    Slayblade, laid nothing, and the offering was empty from then on. The
    stay-or-return question lost its `stay` the same way, so after a reload both
    of its cards meant "head back". `_serialize_choice` now writes the keys only
    some cards carry, and the restore rebuilds the rift cards' destinations.
  - **A crash opening a game's card** (Teamfight Tactics', at 720p): Godot's
    message queue ran out and the game went down. The card's left column
    scrolls, and its proof picture is as tall as the column is wide; a column a
    few pixels too tall grew its scrollbar, which (the column's minimum width
    counting the bar) changed its width in the row, which shrank the picture
    under the limit, which took the bar away — round and round inside one
    layout pass. It wrote no error, only a line on stderr, so the bot's notebook
    held just its last step; the run it left behind was loaded and the card
    opened, which crashed every time. Both scrolls a proof sits in now keep the
    bar's lane (`SCROLL_MODE_RESERVE`: the game card's column and the map's card).
  - **An engine error at every Study or Tinker camp.** A camp leaves for the menu
    from inside the pick's answer, Godot takes the outgoing scene out of the tree
    at once, and the closing redraw (and a deferred `_place_loot_overlay`) then
    asked a page with no viewport where the loot window goes. Both now do nothing
    on a page that is leaving.
  - **"▶ Play the real game" was pressable by a bot**, which is how the launch
    guard came about.
  - Slow frames in the first run of a session were Godot compiling screens on
    first use; the bot warms the page's on-demand screens before it starts, so a
    slow frame it files is one a player would feel.
  - What was the BOT's fault, and fixed in the bot: a body-aimed item (Staff of
    Flame) lights no square, so it is fired at a body (`click_enemy`); and a
    "choose N" grid is toggle cells, which `pressed.emit()` never toggles.
  - **A run that slowed to one frame in 20 s** — what the watchdog's first
    `hang` turned out to be. It held 1,029 relics, nearly all in pairs and
    fours, ~150 of them Ultra Duplicators: a Duplicator gives one extra copy
    PER DUPLICATOR held, the copies include Duplicators, so each one picked up
    roughly doubles the count, and after that every relic arrives 150 times.
    The owner kept it as it is: "it's supposed to be really strong" — so the
    compounding is the design, and `GameState.add_item` says so.
  STILL OPEN: one 10-run session froze after a Scroll of Create Monster on a
  36-body board, before the watchdog existed. The scroll alone on that board runs
  in ~150 ms; it may have been a Duplicator run, but nothing kept that run
  to check. The next one is filed with its save.
  `test_play_bot.gd`: a two-run session played under the test (any engine error
  the game throws fails it, as GUT fails any test), an error filed with its seed
  and its trail and grouped with the same error on another number, the bot's own
  faults kept off the game's count, the run's rules checked, a serious finding
  keeping its save, the watchdog filing a frame that never ends, and a session the
  game did not survive written up at the next boot with the profile put back.
  `test_rifts.gd` and `test_overworld2.gd` hold the rift card and the stay card
  through a real save's JSON, and `test_game_choice_modal.gd` pins the lane kept by both
  scrolls a proof sits in.

- **The board's badges draw their symbols from one cache (4 Dec 2026).** A Label
  shapes its own text every time one is made, and text holding a symbol from the
  glyph subsets (♥ ⚔ 🛡 ☠ ▲ ▼ ▸) is the expensive kind: ~1.5 ms to build a Label
  reading "♥3" against ~0.05 ms for one reading "3". The board builds two to four
  per body on every repaint, so a crowded board spent most of its repaint shaping
  the same dozen strings again. The owner asked to try the fix and see it. The
  badges are `BadgeText` now (`scripts/ui/BadgeText.gd`): a Control styled through
  the same theme overrides as the Label it replaced, which shapes each
  (text, font, size) once into a shared TextLine and draws that. Board repaint on
  a 33-body board went from ~38 ms to ~14 ms (Xvfb, same driver, two runs each).
  NOTHING ELSE WAS MEANT TO MOVE, and it was checked pixel by pixel: 26 badge
  styles (stat pills at every board font, the corner arrows, the boss skull, the
  shield count), drawn once as a Label and once as a BadgeText under the game's
  theme, plain and with Health, damage and shield icons worn — all 52 identical.
  Getting there found four ways a Label is not just "a font and a string": its
  overrides are only read through its own theme type (asking for "Label" by name
  skipped them, hence the `theme_type_variation`); the theme chain hands a bare
  Control a bordered `normal` box a Label never reaches; a line set entirely in
  one shorter face (Px437's own "♥1" at 16) is CENTRED in the chain's height; and
  a top-aligned Label counts its 3px line spacing when it centres a worn icon. A
  worn icon is laid over the badge's own room (`Cosmetics.worn_glyph`), since
  Cosmetics only watches Labels and Buttons. `test_badge_text.gd`: it measures as
  the Label at every board size, shares one shaped line, wears the icons where the
  Label put them, and no body on the board carries a symbol Label (fails on the
  old code). The hero's "♥ 7/7" and the header's note are one Label a board and
  stay Labels.

- **A detour survives a reload (4 Dec 2026).** An event that posts the run off
  to another game (`play_game`, §10) kept the way back and the payout only on the
  page, and the page's save never wrote them. A detour is a whole game played for
  real, so closing the game in the middle of one is ordinary — and the run came
  back with no way home and no payout. When the detour's game was off the map
  (most of what a tag can send you to), the run stood on a game with no edges:
  an offering with nothing in it, for good. The play bot found one. The way back,
  the payout and whether the far side is owed are saved now
  (`capture_view_state`), a reload that owes the far side settles it once the
  page is up, and the report marks it owed before its autosave rather than
  after. `test_overworld2.gd`, two tests that fail without the fix.

- **Memory has a ceiling, and the shield row a length (4 Dec 2026).** The owner
  asked that memory climbing never become an issue. It was climbing: every
  picture loaded on first read (an enemy's, an item's, a card's, an event's, a
  character's, a location's) stayed with its resource for the whole session, and
  so did everything made from one — UITheme's smoothed, enlarged and shrunk
  copies, the costumes, the hats. The bot measured 12–18 MB a game with nothing
  to stop it short of the whole art folder decoded (~3.8 GB); the Customization
  screen alone could pin ~550 MB. All of it is kept in one place now,
  `ArtCache`, under one byte budget (256 MB), coldest first. Over the budget a
  picture is dropped, not destroyed: a screen still showing it keeps it, and the
  next read loads it again (and finds the same picture while anything still holds
  it). The art fields read through it (`GoalEnemyData.load_art`); a picture
  ASSIGNED in code is still the resource's own. `test_art_cache.gd`.
  **The shield row drew one sprite per shield, with no ceiling.** A bot run that
  stacked Shields (the Max Health runaway's run) built ~460,000 controls in one
  frame repainting it and overflowed Godot's message queue: a third crash, by a
  road the repaint gates below did not cover. Past eight shields each pool is
  now one sprite and its count (`×7000`), the timed ones still after the ones
  that stay; a blow on a counted row counts it down. A repaint that changes no
  shield builds nothing (the hero is repainted on every stat and Health signal).
  `test_page_repaints.gd`.
  **The empty boxes the bot kept finding** were the checklist's `+`/`−` column
  on a counted goal ("Defeat 3 bugs"). Once the goal is answered the row is
  locked and has no buttons, and the column built for them was dropped unfreed:
  one orphan per locked counter row, every time the checklist repainted, which
  in a long run with a crowded board is often. It is freed now
  (`ReportChecklist._counter_controls`, `test_leaks.gd`).
  **The board repainted once per body defeated.** Each defeat lays its drop and
  redraws the board (`DropQueue.on_enemy_defeated`), so a blast or a chain that
  defeats dozens in a frame drew dozens of boards: forty defeats built 5,275
  nodes on a 12-body board, and the crashing runs stood 40–57 bodies.
  `Overworld2.refresh_board` keeps the once-a-frame rule the page's other
  repaints keep (forty now build what one does, 161), the checklist's own
  "this one is down" goes through it, and a page repaint settles what it owed.
  **Health, the stats and the purse repainted on every signal**, and one coin
  payout can send hundreds: each Dragon Fruit owned fires on it, moving Max
  Health twice and recomputing the stats, and a pack holding Padding relisted the
  relic strip on every coin. The bot caught 1,000 of each in a frame and 100,000
  new nodes with them. They go through one gate now (`Overworld2._once_a_frame`):
  the first signal in a frame repaints at once, as before, and the rest are owed
  to one repaint at the frame's end. **The reward table was built once per
  chest**, each build bigger than the last (25,000 objects in a frame for ten
  chests); the chests waiting are rolled first and put on it together
  (`PostCombatScreen.add_chests`). **The checklist queued a rebuild per asker**,
  and one tick can ask three or four times; one is owed now, however many ask
  (`ReportChecklist._rebuild_soon`). `test_page_repaints.gd`, each test failing
  without its fix.

- **Bugs the play bot found (4 Dec 2026).** A bot that plays whole runs through
  the real page turned up five; four are fixed here, each with a test that fails
  without its fix.
  **Credit Card stopped working beside any trinket.** `LootPassives.total`
  summed a rule over every passive piece with `int(def.get(field))`, and a
  trinket has no `gold_debt` field: `int(null)` is a script error, so the sum
  ended at 0 and the shop wanted the gold again. A missing rule now counts 0
  (`LootPassives._rule`).
  **A thrown bottle could spend its neighbour.** The use screen and the board's
  aim both kept the pack SLOT the bottle was armed from; a piece taken out
  ahead of it while the player aimed slid everything down one, and the click
  spent whatever took the slot (an Identify, with the bottle still carried).
  Both keep the piece now and ask where it is when it lands
  (`GameState.loot_index_of`, by identity; eleven hand-rolled copies of that
  loop now call it). A bottle that has left the pack takes its aim with it and
  spends nothing.
  **Picture copies were kept per load, not per picture.** `UITheme`'s smoothed,
  enlarged and shrunk copies were keyed by the texture object's id, and a
  picture nothing holds is loaded again as a new object, so every reload made
  and kept another copy. They are keyed by path now, and a picture with no path
  keeps its copies on itself.
  **Nodes nothing freed.** The bot watched the orphan count reach 556 in 31
  games. A pack cell built a picture for a chest it never showed and a second
  picture on the drop modal's single offer, the board's "off field" label was
  taken out of the tree while nothing waits (an orphan while the board lived and
  after it went; it is hidden now instead), and the boss notice dropped its
  portrait row unfreed when no boss on the table had art. `test_leaks.gd` counts
  orphans around each.
  **The crash** was Godot's message queue overflowing: ~400,000 new controls
  queued their layout in one frame and the engine segfaulted. One dump shows 252
  pack changes in that frame, each repainting the whole board; the page now
  repaints for the pack at most once a frame (the first change at once, the rest
  folded into one repaint at the frame's end, `Overworld2._on_inventory_changed`).
  Two other crashes showed no such burst, and the bot, set to report any frame
  that builds thousands of nodes, found the second road to the same pile: the
  run's own `loop_changed`, which repainted the page on every emission outside
  an enemy turn. A Brimstone + Hot Bombs blast lays a tile on every cell of its
  cross and stuns every body its rays cross, each an emission of its own: one
  bomb, 40 repaints, 30,000 nodes in a frame. The loop's repaint keeps the same
  once-a-frame rule now (`_on_loop_changed`); every action on the page already
  ends in a repaint of its own, which settles what the frame owed, so only a
  change made from outside the page waits for the frame's end.
  A status change repainted the page straight off its own signal and was set
  again on every change of Health (5,000 nodes in a frame from one game's
  heals); it goes through the same gate now. `test_page_repaints.gd` holds all
  three: forty changes in a frame build what one does. Tests that changed the
  loop directly and read the page in the same frame now wait a frame or repaint
  (the shared `open_at_first_offering` and `test_overworld2`'s `_pick_solo` end
  in one).

- **Rare is purple everywhere (4 Dec 2026).** The Collection coloured events,
  objects and shopkeepers off a palette of its own with a blue Rare (and a paler
  green and a deeper gold), while its own item, trinket, bag and weapon cards were
  purple; the item reward screen had a third copy. Both read `UITheme`'s palette
  now, and the reward screen colours an item's name by `UITheme.item_color` like
  every other screen that draws one (a Boss relic red, a Starter cyan).

- **One parent for every kind with a picture (3 Dec 2026).** Fourteen resource
  classes declared `id`, `display_name`, `file` and the same `art_file()` word for
  word, and the seven loot kinds `rarity` and `rarity_index()` as well; they
  extend `ContentData` and `LootData` now (`scripts/resources/`), and
  `test_redesign2.gd` fails if a script grows its own copy back. Every rarity
  word, a loot kind's or an event's, is read by `RarityStyle.index_of`, which
  `Data.rarity_index_of` and the Collection had each repeated with their own name
  list. No `.tres` and no generator changed (`check_data_sync`: no drift).

- **Luck reaches four more rolls (3 Dec 2026).** The sweep below found four
  chances still rolled on a bare `randf()`, outside Luck; the owner put them in.
  **The Crown's bonus level** and **a Fanny Pack's extra Charge** are rolled
  `Favour.HIGH` — the outcome each is carried for. **Burn setting a carried
  scroll alight** is `Favour.LOW`: positive Luck keeps the scroll safe (at 4 Luck
  the 25% is about 1.6%), negative Luck makes it likelier. **Bombing Isaac's
  Shopkeeper** now rolls on one scale from worst to best — a spider on the board,
  nothing, 1-5 gold, the Steam Sale — in the bands it always had (33 / 33 / 33 /
  1), so Luck keeps the better roll and the gold is rolled high too; at 0 Luck
  the odds are unchanged (`ShopSystem.bomb_outcome`). Each rolls on its own rng
  seeded off the run's stream (`Stats.run_rng`, which the lost-run spawn already
  did by hand), so a seeded run stays seeded. The identify drop and the enemy
  status recoil stay outside Luck, as the owner decided.

- **A consistency sweep: one copy of each rule (3 Dec 2026).** A pass over the
  project for places that had stopped following its own stated rules, or that
  carried their own copy of one.
  **The generators share their cell helpers** (`tools/_sheet.py`): sixteen
  scripts each carried `slugify` / `_clean` / `gd_str` / `rows`, in five
  variants. Abilities, pills, statuses, mechanics and players never took a game's
  name off an id (the 29 Nov rule), nor did the events, objects, curses and
  shopkeepers that borrowed the status sheet's copy; now every content sheet
  does. Song ids keep their own rule (`plain_slug`), since every player's unlocks
  are keyed on them; cards keep spelling out `?`. `check_data_sync`: no drift.
  **Every count goes through `Plural`**, as its header always said: 90 lines in
  35 files tacked on an `s` by hand, and the wand's unit lines read "2 units dies
  where it stands". `test_plural.gd` now reads the source and fails on a
  hand-rolled one.
  **The Luck chip and the full inventory described the old Luck** (a coin flip
  per point) after the 1 Dec change to a sure reroll per two points; both now
  quote `Stats.luck_summary`, built from the constants the roll uses.
  **A status is drawn through `Cosmetics.status_art`** on the Goals Beaten view
  and the report summary too, so a worn status icon shows there.
  **Pills, potions and wands deal their looks one way**
  (`LootSystem.deal_looks`), the same shuffle as before so a seed deals the same
  alphabet. The docs' autoload count (29 / 30 / 30) is 31.

- **Freeze Ball and Glacier, from Ball x Pit (2 Dec 2026).** Two weapons fired as
  Earthquake is (a ray from you, 1 bounce):
  **Freeze Ball**, Common 1x1 — Stun 1 and +1 Freeze to what it hits; goal "Use a
  ball of ice". Named Freeze *Ball* so it never reads as the status;
  **Glacier**, Rare 2x2 — Earthquake's 3x3 round every enemy it hits, the 3x3
  laying the Freeze and the hit the Stun: Stun 1 on what it struck, +1 Freeze on
  every enemy in the 3x3; goal "Form a structure with ice". That split is a new
  Effect word, `stun N on hit` (`WeaponData.stun_on_hit`, docs/loot-passives.md
  §12). Freeze Ball + anything with "rock" (Earthquake) evolves into Glacier, the
  Earthquake used up — Ball x Pit's own fusion. Glacier also drops as loot.
  `tools/oneshots/_glacier_setup.py`; tests `test_glacier.gd`.

- **Ice Armor, from Backpack Battles (1 Dec 2026).** Three trinkets and the game's
  own recipe:
  **Snowball (Backpack Battles)**, Uncommon 1x1 — at the start of combat a random
  enemy gains +2 Freeze;
  **Leather Armor**, Uncommon 3x2 (three tall, two wide, as in the game) — at the
  start of combat, +3 Temporary Shield;
  **Ice Armor**, Rare 3x2 — +4 Temporary Shield and a random enemy +3 Freeze.
  Leather Armor + anything with "snowball" evolves into Ice Armor, both used up.
  It is the first evolution that is a trinket on both sides, so `EvolutionData`
  grew `base_type` / `result_type` and `WeaponSystem` `result_def` and friends
  (docs/loot-passives.md §13). Brotato's Snowball is now **Snowball (Brotato)**
  (two games share the name) and carries `snowball` too, so either Snowball
  counts. `tools/oneshots/_ice_armor_setup.py`; tests `test_ice_armor.gd`.

- **Four freeze pieces from research (1 Dec 2026).** The owner took four of the
  freeze candidates:
  **Ice Cube** (The Binding of Isaac: Rebirth, trinket) — when a game is chosen,
  20% that a random enemy gains +1 Freeze, rolled through Luck;
  **Ring of Frost** (Mewgenics, trinket) — when an enemy hits you, 25% that it
  gains +1 Freeze, rolled through Luck;
  **Ice Cubes** (Mewgenics, weapon) — at an enemy in the front 3 columns, Stun 1
  and +1 Freeze, charged by "Use an ice cube";
  **Potion of Frost** (Shattered Pixel Dungeon, Rare) — drunk, +5 Freeze on you;
  thrown, +5 Freeze to the enemy on the square, THEN the Ice tile there, so the
  Freeze cancels any Burn first and the ice stays.
  New for them: the `enemy_hit_you` and `game_started` item triggers (the second
  because `game_selected` fires before a game's bodies walk on) and the weapon aim
  `enemy N`. `tools/oneshots/_freeze_loot_setup.py`; tests `test_freeze_loot.gd`.

- **Luck: every 2 points a sure reroll (1 Dec 2026).** Luck was a 50% coin per
  point for a reroll; now every 2 points of Luck are one reroll for sure, and a
  point left over is a 50% chance at one more (`Stats.luck_rerolls`,
  `Stats.effective_chance`). The average is the same; 2 Luck no longer rolls no
  reroll a quarter of the time. On a 25% chance: 34.4% at 1 Luck (unchanged),
  43.8% at 2, 50.8% at 3; −2 Luck puts it at 6.25%.

- **Ice stays, and catches what walks on (30 Nov 2026).** Ice has no clock now
  (`Decay: Until Removed`, a new value for the `tiles` sheet's `Decay`): it stays
  until fire or a burning body melts it. A body walking onto the board onto ice
  slides on forward, as one stepping onto it does. A clockless tile's hover reads
  "until something clears it". `tools/oneshots/_ice_until_removed.py`.

- **Ice meets fire, and the ice is joined up (30 Nov 2026).** A burning enemy
  entering ice loses 1 Burn instead of gaining Freeze, and the square melts away
  — one Burn a square as it slides across — and a frozen one walking into fire
  spends 1 Freeze and puts it out. Fire laid on ice, or ice on fire, leaves the
  square bare (Fire's and Ice's tile-to-tile `Interactions`,
  `tools/oneshots/_ice_fire_cancel_setup.py`). Neighbouring squares of ice now
  join over the gaps between squares, the pattern running on from one to the
  next, on the floor and in frozen bodies alike.

- **Ice: a tile that freezes and slides (30 Nov 2026).** A second way to freeze.
  Crypt of the NecroDancer's floor ice is a new `tiles` row: anything that enters
  it — walking, pushed, shoved — gains +1 Freeze and slides on the way it came
  until something blocks it or it is off the ice, each square of ice adding
  another Freeze; a frozen body pushed onto ice slides on past its 3 squares. It
  lasts 3 games. It is drawn as NecroDancer draws its floors: the whole square,
  UNDER the body (a new `Draw` column, `Floor`), its 24 px art at a whole
  multiple of the square. Frozen bodies are drawn in the same ice now — one tile
  per square, behind the enemy and again over it at 45% (the owner's pick of two
  mock-ups). Nothing lays ice yet. `tools/oneshots/_ice_tile_setup.py`; tests
  `test_ice_tile.gd`.

- **A frozen body's push slides it up to 3 squares (30 Nov 2026).** Still one
  push, still free, but the block slides up to 3 squares in the direction picked
  (`GameLoop2.FROZEN_PUSH_TILES`), stopping at the first square with no room —
  or in fire, where it melts. The pill reads "➜ Push 3", and each arrow's
  tooltip says how far that way goes. The sheet's wording for the Frozen Body
  and Freeze's enemy side says so (`tools/oneshots/_frozen_push_three_tiles.py`).

- **A Push button on the ice (29 Nov 2026).** A frozen body with its push left
  carries a "➜ Push 1" button (the arrow the owner picked, 30 Nov, off a sheet of
  21 icons drawn on the pill: the 💨 was a smudge at that size; ➜ is new in
  `fonts/NotoSansSymbols2-Subset.ttf`) along the bottom of the ice, the same button as
  the Push verb under your portrait; pressing it brings up the arrows, and it
  goes once the push is spent. It replaces the bare 💨 in the corner. The ice's
  ♥1 moved to its top-left to make room. It is ice blue to match the block, and
  a small pill the size of a pack cell's Use button, in the same tight font,
  centred on the ice's bottom line.

- **An L freezes into an L (29 Nov 2026).** A frozen body's ice is drawn in its
  footprint's own shape (`scripts/redesign2/FrozenIce.gd`) rather than as a
  picture stretched over its box: Skeletal Bastion's and Gremlin Nob's L's are
  L's of ice, the notch bare floor, and the enemy's picture is clipped to the
  ice so none of it sits outside. Rectangles look as they did.

- **Back to the stand-in ice (29 Nov 2026).** The owner set Brotato's ice cube
  aside: a frozen body is drawn with the pale ice block of `_freeze_art.py`
  again, as a stand-in until one is drawn for it. It keeps what came with the
  cube: nine-sliced to the footprint (rounded corners stay round on a long
  block), the whole enemy centred inside, and the ice laid over it again at 55%
  so the frost and outline lie over the sprite's edges. The Freeze status icons
  are unaffected.

- **The Gigantic Vermin is 1x2, and the ice cube stretches (29 Nov 2026).** The
  rat is two squares wide and one high (`enemies` Size `2x2` -> `1x2`), its
  picture cropped to its drawing and padded to exactly 2:1
  (`tools/oneshots/_gigantic_vermin_1x2.py`). A frozen body's cube is nine-sliced
  over its block, so a long body is a long block of ice rather than a square cube
  with board either side, and the enemy is centred in its front face with the
  cube's black outline drawn over its edges.

- **The Frozen Body is Brotato's ice cube, and Freeze has 21 icons (29 Nov
  2026).** A frozen body is drawn as Brotato's ice cube (the wiki's 128 px
  original) with the whole enemy sprite inside its front face, behind a
  see-through copy of the face, its ♥1 and push badge on the cube's corners.
  The owner took all 21 Freeze status icons found on the wikis of the 78 games
  already searched for icons (`images2.0/icons/Statuses/Freeze/`): Across the
  Obelisk's Chill and Cold, Dead Cells, Dicey Dungeons, Don't Starve, Elden Ring
  Nightreign, Enter the Gungeon, For the King, Halls of Torment, Inkbound's
  Frozen and Frostbite, Mewgenics (its SVG drawn at 256 px), Noita, One Step From
  Eden, Path of Achra, Ravenswatch, Ring of Pain, Risk of Rain 2, Rogue Legacy 2,
  Super Auto Pets and Backpack Battles. `research.py` now treats every status as
  an icon kind before its folder exists.

- **Burn and Freeze cancel, fire melts the ice (29 Nov 2026).** An enemy
  carrying Freeze that gets Burn loses both, and the same the other way round:
  a new `Cancels` column on the `statuses` sheet, written on both rows. A frozen
  body that gets Burn — fire on any of its squares, or pushed into fire —
  thaws and leaves the grid (Frozen Body's `Interactions`: `tile fire:
  remove_unit`). The frozen body now wears its ♥1 the way a poop wears its
  Health. `tools/oneshots/_freeze_burn_cancel_setup.py` made the sheet edits.

- **Freeze, a ninth status (29 Nov 2026).** On you it is a debt like Bleed's:
  don't freeze or lock anything in the game you play, or take 3 Damage, for X
  games. On an enemy it is a new kind of row, **`every_game`**, offered every
  game the body stands: tick it if you didn't freeze or lock anything, and when
  the game is handed in the body gains 1 Stun. Beat its goal while the row is
  ticked and it **freezes** where it stood instead of leaving the board. The kill
  pays as usual, and what is left is a **Frozen Body** unit over its whole
  footprint: 1 Health, it blocks the lane like a poop, only enemies can damage
  it (your bombs, potions and wands pass it by), and clicking it brings up
  arrows to push it once, free, in any direction. The board draws it as the
  enemy's own picture under ice. The tick and the goal can come in either
  order, and unticking thaws what the row froze that game. The icon is ❄
  (`tools/build_status_art.py`, which now takes names to redraw just those).
  `tools/oneshots/_freeze_status_setup.py` added the `statuses`, `units` and
  `goals` rows; `docs/games-first-redesign.md` §13.1 has the rules, tests
  `test_freeze.gd`.

- **The red ✕ never blocks a Use, and the lock is an icon to earn (29 Nov 2026).**
  A button wearing the ✕ stays enabled and the ✕ takes no mouse, so the press
  goes through (checked with a real click on screen: the Whetstone is used,
  upgrading nothing). The 🔒 is a new icon kind, **Locks**
  (`images2.0/icons/Locks/`, `Cosmetics.GLYPHS`, `Cosmetics.lock_art()`), so a
  worn lock icon stands in for it on locked silhouettes, the "🔒 Locked" card and
  locked Radio songs. The 78 games already checked for icons were searched for
  their own lock pictures, and the owner took 9 of the 13 found: Battle
  Brothers, Dicey Dungeons, FTL, For the King, Halls of Torment, Iratus, Rogue
  Legacy 2, Hades and Darkest Dungeon (not Enter the Gungeon's jail lock,
  Soulstone Survivors', Isaac's Broken Padlock or Balatro's Locked Deck).

- **Whetstone, War Paint, and a Use button's targets (29 Nov 2026).** Slay the
  Spire's **Whetstone** and **War Paint** are Common relics with one use: Upgrade 2
  random different attacks (attack cards and weapons) or skill cards. Twelve Slay
  the Spire cards that are Skills there are tagged `skill` now. The Whetstone is
  tagged `whetstone`, so it counts for Wooden Sword → Hero Sword and Hero Sword →
  Hero Longsword. The Backpack Battles one is renamed **Whetstone (Backpack
  Battles)** under the double-name rule. **Hovering a Use button lights what it
  would act on** in green, and puts a red ✕ in the button's place when there is
  nothing: the two relics and Smelter, identified scrolls (Enchant Weapon,
  Identify, Remove Curse), Bloodletting and Offering, Prepared and Nightmare,
  Fiend Fire's row, and Evolve (`UseTargets.gd`). Poe's goal reads "Beat a game
  while having been stinky", so it is not read as stinky at the moment the game
  is won. The art is Slay the Spire's own 156px relic pictures.
  `tools/oneshots/_whetstone_war_paint_setup.py` made the sheet edits.

- **Garlic, Soul Eater, and Poe's unlock (29 Nov 2026).** Vampire Survivors'
  **Garlic** is a weapon now: Common, 1x1, it aims itself and Stuns 1 across the
  whole front column, on Poe's goal ("Beat a game while being stinky"). Poe Ratcho
  starts with it instead of Pummarola. It evolves into **Soul Eater** (Rare, 1x1,
  Stun 2 across the front two columns, +1 Health for each enemy hit), and so does
  the Backpack Battles Garlic trinket: an evolution's Requirement 1 can be a TAG
  now (`Any Item or Loot with "garlic"`), any piece carrying it is what turns, and
  the heart it needs (Hollow Heart, Pummarola, anything with "heart") is kept.
  Requirements count any kind of pack loot carrying their tag, not only trinkets.
  A trinket that can evolve says Evolve in the pack. The first Soul Eater unlocks
  **Poe Ratcho** (a new `evolve <weapon>` achievement condition,
  `GameStats.evolutions`). The **Whip** and Bloody Tear take Antonio's goal, "Beat
  a game while having defeated a vampire". A new area word, `N columns`. The
  pictures are the wiki's own sprites at their native 16x16. **Names two games
  share carry their game in parentheses**: the two Garlics and the two Fanny
  Packs, with ids unchanged (`tools/_names.py`, checked in CI by
  `tools/check_name_doubles.py`). `tools/oneshots/_garlic_soul_eater_setup.py`
  made the sheet edits.

- **Loot unlocks (29 Nov 2026).** Achievements can unlock a piece of **loot** now,
  under a new Loot tab. Five pieces that are unlocks in their own games are
  locked here as well, each behind something close to the original: Red Candle
  (donate 400 gold to the Donation Machine), Ancient Recall (use 20 pieces of
  loot), Hairpin (charge something with an effect 20 times), Crown (reach level
  10 in one run) and Blueprint (win a run). A locked piece is never rolled: every
  relic, card and trinket pool leaves it out until its achievement is done, and
  it can drop the moment it is. Two new lifetime counts came with them,
  `GameStats.loot_uses_total` (not a relic's active, the owner said, and not an
  echo) and `effect_charges_total` (one effect is one time; the end-of-game
  charge, a weapon's goal and a food's count are not effects). In the
  Collection, anything locked and not yet seen has a 🔒 on its silhouette, and
  its "???" page says what opens it; locked heroes in the character picker have
  it too. The owner first asked for Ironclad → Silent → Regent as well, then
  dropped it, since the game has no Silent. `docs/achievements.md` has the
  rules; `tools/oneshots/_achievements_loot_unlocks.py` wrote the five rows.

- **28 Nov upload: 2 new games, 4 connections, 8 newly owned games.** Food
  Devils and Goobies 2 are on the chart and the drawn map with their covers,
  joined by Darkest Dungeon and Hades → Food Devils and by Goobies and Risk of
  Rain 2 → Goobies 2, with three proof screenshots. Berserk Mode, Dungeons &
  Jewels, Forestrike, Genome Guardian 2, Korridor, Schism, The Bazaar and Tiny
  Auto Knights are owned. `map_layout.tres` is re-baked (1,021 games, 1,670
  lines), `Map Calc` / `Map Analysis` are rewritten for the two new rows, and
  `RoguelikeMap.svg` is exported again at scale 5. That export came from draw.io's
  own renderer (`viewer-static.min.js` in headless Chromium, `Graph.getSvg`)
  rather than the desktop app, so each label's fallback for viewers without
  `foreignObject` is plain SVG text instead of a PNG. Browsers draw the same map.
  Research covered both games for every kind. No connections came up beyond the
  owner's: Food Devils' developer names Fire Emblem and Hades, and Fire Emblem is
  not a roguelike. The Goobies 2 brief's wiki turned out to document the
  *first* Goobies, so its candidates (Amam, Runner, Tree Hugger, Dizzys Ball and
  its evolution, Dizzy Wizzy, Spinky Winky, Cracked Heart, Symbol Of Pain) are
  filed under Goobies, which had never been researched. Food Devils gives
  Syndeer, Tortlumber, Charcoal Roast, Soulful Soup, the Business Logs event and
  the Ashen Forest.

- **MapView, and Show on map (28 Nov 2026).** The owner agreed to two follow-ups.
  The map's classes are named for what they are now: `AtlasView` is `MapView`,
  `AtlasLayout` is `MapLayout`, the baked file is `data/map_layout.tres` and the
  tests are `test_map_view.gd`. A game's page in the Collection has
  **🗺 Show on map** beside Play and Steam, for a game the drawing has: it opens
  the map over the Collection on that game, zoomed in with its card up and its
  lines lit, switching Owned off if it would hide the game.

- **One map: the drawn one, now in Extras too (28 Nov 2026).** The owner: "get
  rid of the atlas and instead let's have the new map replace it and also include
  it in the extras section." The computed star chart is gone entirely: the
  Collection's *✦ Show constellation* button, `tools/bake_atlas.py`, the five
  baked skies (`data/atlas_layout*.tres` but the map), `AtlasLayoutBuilder` (the
  runtime re-layout behind the Collection's filters and the Tree), the catalog
  mode in `AtlasView` with its filters, capitals, hulls and cover art, the fields
  `AtlasLayout` kept only for it, the importer's re-bake step, and their tests
  (`AtlasView` went from 3,878 lines to about 2,900). The drawn map that already
  served a run, Run History and the run-over screen is the only map, and the main
  menu's Extras has a **🗺 Map** button after the Collection that opens it with no
  run on it: no road, rifts or markers, and All games by default, remembered
  apart from the run's Owned default. "Outside a run" is read off whether a run
  page is mounted, since `GameState.phase` never leaves MENU in a fresh run. The
  run-over screen's button reads "See the run on the map".

- **The rank-up wheel, hardened (28 Nov 2026).** The owner asked for its weak
  points to be found by questions, and answered them. It spins clockwise only
  now, whichever way it is flung, with two arrows round the rim saying so. How
  it ends is mixed up: a clean stop, a near-miss that settles on the slice
  before the prize and creeps over, an overshoot that rocks back, or a long
  crawl (each one a list of legs that always ends on the prize). The slices for
  show are what is still locked first. A held reward is kept in the profile's
  `held_rank_rewards.json` until shown or toasted, so a crash or a closed window
  loses no announcement. Smaller fixes: a reward carries its kind and name as
  fields rather than the card cutting its toast apart; the summary's Skip is
  called Skip; `tools/gut.sh` fails a run in which a test file did not parse
  (GUT reports those green); and the glyph fonts build to the same bytes twice
  (fontTools was stamping the build time into each file) at pinned versions.
  The wheel's symbol is 🛞, the owner's pick from a sheet of 21.

- **The rank-up wheel (28 Nov 2026).** The owner: "something to play when the
  player ranks up. It should look like a roulette and the player can spin it."
  A rank still draws and saves its song, letter or look the moment its XP
  lands, so nothing earned can be lost to a quit. What moved is the TELLING: while
  a game is on, the toast is held (`RankRewardQueue`), and the report's summary
  page offers 🛞 Rank-up rewards or Skip. The rewards page spins one wheel per
  reward (`RewardWheel`), the game's and then the character's. A click, a drag
  and let-go (its speed and direction carry on), or Spin sets it going; it always
  comes to rest on what was drawn, and a click while it turns lands it at once.
  The other slices are what the same game or character could give, for show.
  Each landing shows a card with the thing itself to use at once: ▶ Play now, Wear
  on Zoe, Wear on Retro Bat, Use this icon, each undone by a second press (a
  title letter has no button; it is already in the title's pool). Skip on the
  summary toasts them all as before, and anything held with no wheel to show it
  (the run ends on the report, a game left without one) is toasted then. Radio
  also holds lining the new song up next until it is shown. Two small things on
  the way: a black logo letter (Haste's) sits on a light plate on the wheel, and
  the rank bar's tooltip no longer says every rank is a song.

- **The suite in parallel, here and on CI (27 Nov 2026).** The owner asked for
  the 25-minute suite to be faster, then for CI too. `tools/gut.sh --parallel`
  runs one shard per core, each keeping every N-th test of every file
  (`GUT_SHARD`, read by `test/pre_run_hook.gd`) in its own `user://`
  (`XDG_DATA_HOME`): ~3.5 min on four cores. CI splits the suite eight ways over
  two runners and keeps Godot's asset import in the Actions cache; a push went
  from ~11 min of CI to ~4. Per-test times (`GUT_TIMES=1`) found
  `test_no_two_covers_can_overlap` decoding every cover in the catalog for its
  aspect ratio, 112 s — it reads the PNG and JPEG headers now and takes under a
  second. Sharding also exposed four tests that leaned on their neighbours or
  were only usually true (docs/test-flakes.md): two that left a save's resume
  pending, one counting toasts across a frame, and the event bag's, which read a
  small rung refilling inside its pass as a repeat. And a real default:
  `RunConfig.min_path` said 5 where every run uses RunGraph's 4.

- **Two more off the boot (27 Nov 2026).** The owner: "are there any more
  efficiencies that we can work towards?" Measured first: a bare Godot starts in
  87 ms, this project in ~2.4 s, and the time is ~1.7 s of compiling scripts
  before any autoload runs plus ~460 ms of `Data` loading content — of which the
  song catalog and the 1,019 game files were 191 and 182 ms.
  - **The songs are columns.** `data/songs.tres` held 3,112 `SongData`
    sub-resources and took ~190 ms to parse at every boot. `data/songs.json`
    holds one array per field and `Data._load_songs` builds the same `SongData`
    in ~20 ms (all 24,896 fields checked equal against the old file). The
    generator keeps its name and every check it made; `SongLibrary` is gone.
  - **The developer panel is not an autoload.** Its thousand lines were compiled
    on every boot for a tool a normal session never opens. `DevTools` is now a
    stub that owns the backtick and loads `scripts/dev/DevPanel.gd` by path the
    first time it is pressed, forwarding what the tests reach for: ~170 ms off.
  Together with the lazy item and character art earlier today, a headless boot
  went from ~2.7 s to ~1.9 s best (~2.1 s median).

- **One unlock refresh a frame (27 Nov 2026).** The owner, on the one improvement
  the review left: "if you could cut to a single refresh that seems like it would
  be a good thing". A report fires `GameStats.changed` five times and Radio,
  TitleUnlocks and Cosmetics each re-walked their whole catalog on every one.
  They mark themselves dirty now and refresh once at the end of the frame
  (`_queue_unlocks`), and every read catches up first (`_flush_unlocks`), so
  nothing asking straight after a change sees stale unlocks. Five changes cost
  ~56 ms where they cost ~240 ms. A song's toast comes at the end of the frame
  its change landed in rather than mid-report.

- **A code review pass: freed captures, dead code, lazy art (27 Nov 2026).** The
  owner asked for a search through the whole code for issues and optimizations.
  The suite's own log was the best lead: 3,846 green tests were raising ~170
  engine errors nobody saw, every one a real bug.
  - **Ownerless lambdas outliving what they captured.** A lambda made in a
    `static` func (or one that never touches `self`) belongs to no object, so a
    connection or deferred call made with it is never cleaned up. LootGrid's
    deferred button placement raised "Lambda capture at index 0 was freed" on
    every haul screen closed; GoalsBeatenView's fit and LootDropModal's bin row
    could too. Each is a bound method now, whose freed arguments only fail
    `is_instance_valid`.
  - **Awaits that resumed after their screen was gone.** `EventModal2._fit` and
    the Collection's detail fit waited a frame with `await` and woke up after an
    event had ended the run, or the Collection had closed. They wait through
    connections the node owns now (`Collection._after_frames`).
  - **A teleport's game card that never appeared.** Closing the loot-use screen
    without its Continue released the held arrival from `_exit_tree`, where
    Godot refuses an `add_child`; the release waits for the page's next idle
    step. Deferred focus grabs go through `UITheme.focus_soon`, which checks the
    button is still in the tree.
  - **Enemies compared by object** in `OfferingCards` (CLAUDE.md asks for ids),
    and **dead code** the documented scan found: PostCombatScreen's tally panel
    (still refreshing on every Health change with nothing to draw into) and a
    chest-roll path nothing filled, `BattlefieldView._nullified_ids`, and two
    test helpers.
  - **Item and character art loads on first read**, from a path, as covers and
    enemies already did (`ItemData.image_path`, `CharacterData.portrait_path` /
    `icon_path`; the generators write them). Boot's eager art went from 3,412 KB
    to 153 KB and a headless cold start from ~2.7 s to ~2.4 s, on every launch
    and every test file run.

- **The page fits instead of hiding its scroll bar (27 Nov 2026).** The owner, on
  the review of the 26 Nov pass: "do the honest fix not removing the scroll bar".
  The bar came from the board's column, sized for a 720-tall canvas with 2 px to
  spare, so a header a few px taller put the page over. The vertical bar is back
  on AUTO, and `Overworld2._fit_board_to_room` measures the column's overflow and
  caps the grid by exactly that much plus 4 px (`BattlefieldView.set_height_cap`),
  lifting the cap whenever the room, the grid or the column sharing changes. The
  hero's statuses are 30 px like its shields again (`HERO_PIP`, one constant for
  both, clocks at `HERO_CLOCK`). The CheckBox fix now sets `hover_pressed` only:
  setting `disabled` too had made every CheckBox 16 px shorter. And the proof
  viewer the game card and the map's connection card each carried is one file,
  `scripts/ui/ProofView.gd`; the menu art's free lists are kept per kind of art,
  so a spawn picks from six lists rather than scanning the pool.

- **The menu's art mix, swapped (27 Nov 2026).** The owner: "swap the
  percentages for costumes and hats with the enemies and bosses, and swap the
  earned icons with the characters". Only covers (30%) and icons (10%) had a
  number before; everything else was the room left over (costumes and hats
  ~27%, enemies ~4.5%, characters ~3.6%). Every kind has its own share now
  (`MenuFallingArt.SHARES`) and a piece picks its kind by them: covers 30%,
  enemies and bosses 27%, loot 25%, characters 10%, costumes and hats 4.5%,
  icons 3.5%. The characters are twelve pictures and none falls twice at once,
  so at 150 pieces they top out near 8%.

- **The map, the hero and Customization (26 Nov 2026).** The owner's list. On the
  run's **full map**: every box is outlined in its game's type colour, and a
  clicked game's lines are drawn over the roads in that colour, cased in orange
  where the line is a step of the optimal path (a neighbour on it is ringed
  orange too); hovering a rift's swirl puts up its card as a box does; the two
  switches (Optimal | Full, All games | Owned) moved into the header row, so the
  map has one bar of options; the "YOU ARE HERE" and "THE AMULET" captions are
  gone (the rings stay); and a connection's card shows its proof screenshot or
  clip poster, with the two covers smaller to make room. On the **run page**: the
  character's icon sits a little smaller inside its badge on the player's
  portrait, and the hero's shields are 30 px (from 22) with an 18 px clock. In
  **Customization**, each tab with looks has 🎲 Random all (`Cosmetics.choose_all`),
  and a ticked game's name in Title Letters no longer loses its last letter when
  hovered: the theme never set CheckBox `hover_pressed`, which fell back to
  Godot's stock style and its 4 px margin.

- **Forge, the Sovereign Blade and Zoe's Courier's Board (25 Nov 2026).** The
  owner's upload changed four characters, Burning Blood, six boss footprints and the
  weapons' `cell` areas (now `1x1`), and added the Entomancer boss; the goals it
  typed into owner sheets (Zoe's "Successfully deliver something", Entomancer's
  "Oneshot a bug 7 times") were carried up into `goals`. Burning Blood's "+ 5%
  Health" became +2 Health (asked: "just make it +2 health"). New: **Courier's
  Board** (Haste), Zoe's starting relic, +1 Dash for every 2 games perfected and
  counted on the relic; **Sovereign Blade**, an N/A-rarity weapon only the Regent's
  start and Forge make; **Forge** (`Forge.gd`: a first forge makes the blade at
  1 + N Stun, later ones upgrade it); and the Regent's cards **Wrought in War**,
  **Bulwark**, **Seeking Edge** (a passive card with one use, and the blade hits the
  whole row) and **Furnace** (Forge 1 every second game won). The upload's new
  loadout words work too: the Manager's "1 random Coin Loot" and Zagreus's "Choose
  1 of 3 Random Weapons", asked on the drop screen in a new pick-one mode.
  docs/loot-passives.md §22.

- **Icons: sub-tabs, and Random without the glyph (24 Nov 2026).** The owner:
  "make sure Random customization should not include base icons", "only things
  that are not from video games", and "add some sub-tabs for the customization
  screen to make it look cleaner" (the Icons tab, Symbols / Statuses). An icon
  slot's Random rolls only unlocked game icons, the glyph only while none is
  unlocked; costumes and hats keep their default in the draw. The sub-tab bar
  sits above the scroll so it never scrolls away, and each status's name is a
  heading now that statuses have a page of their own. Also from the upload:
  Inventorix, Leap of Fate, Necropolis, Teleglitch and The Last Flame owned.

- **Status icons from the games (22-23 Nov 2026).** The owner: "let's look for the
  status logos from previous checked games, give them to me to check piecemeal",
  then "now do some other games". 106 game icons for the eight statuses went in
  over eight numbered sheets, from the 27 games of earlier icon rounds and about
  110 more owned games, each one an unlock worn in place of the basic glyph
  (`Cosmetics.status_art`); there are 118 in all now. HoloCure's Haste clock went
  in as a Timer instead ("use 19 as a timer"). Every status folder is a kind of
  its own in `tools/icon_research.py` (a yes had been bound for `Statuses/`
  itself), and `add` gives a candidate its ID at once, because a sheet drawn
  before `research.py build` numbered every candidate "" and `answer` refused it.
  What was held back was shown afterwards on its own sheet ("let me see the ones
  you didn't offer me"), and 13 of the 48 were taken.

- **Mewgenics' Bleed and Poison pieces (22 Nov 2026).** The owner: "Let's add
  some mewgenics items that have to do with the bleed and poison statuses". Two
  relics: Empty Syringe (syringe; +1 to every Bleed or Poison you lay, through
  `GameLoop2.player_stun`, which now grows every status the player lays and not
  only Stun, so potions, wands and a card's bounces ask it too) and Bee Stinger
  (bug, bee; every enemy a weapon or an attack stuns gains 1 Poison, Envenom's
  `enemy_stunned`). Two weapons, both one square of the front column: Rusty Razor
  (1x1, 2 charges, `stun 1, poison 1, bleed 1`, "Defeat an enemy with a rusty
  weapon") and Shard of Glass (glass, 1x1, 3 charges, `stun 1, bleed 1`, "Break
  glass 5 times"). A weapon's Effect cell takes `<status> N` now. Rarities and art
  from the Mewgenics wiki (its `ITEM_*.svg`, drawn at 800 px).

- **The Silent's poison cards (22 Nov 2026).** The owner: "lets actually make
  poison work in game by adding some slay the spire cards". Poisoned Stab (Stun 1
  and 2 Poison; Upgrade Stun, Poison), Deadly Poison (3 Poison; Upgrade Poison),
  Bouncing Flask (2 Poison to a random enemy, three times, the same one possibly
  twice; Upgrade Bounce, +1 bounce), and two passives: Envenom (every body a
  WEAPON or ATTACK card Stuns takes 1 Poison — the new `enemy_stunned` hook) and
  Noxious Fumes (at every enemy turn's start, 1 Poison to the two columns nearest
  you — `enemy_turn_started`, `target=front2`). Slay the Spire's rarities and the
  wiki's card art.

- **Before the PR (22 Nov 2026).** A status's stack count rides its icon on the
  checklist ("put the number next to the icon instead of a x2 to the side"); a
  chest's choices go into the Collection quietly and only the one taken is
  toasted (the toasts were naming what was inside before the pick); Poison's card
  says "once ticked" until it is; "no burn limit" (Burn's `Max: 3` is gone); the
  statuses sheet's `Game` column is deleted; and the key-roads test deals a new
  run until it has a key road, rather than going Pending one run in eight.

- **Poison (22 Nov 2026).** The owner: "Defeat an enemy using a status effect —
  on the player it would need to be done or it would do damage equal to the
  stack, it goes down every game; on an enemy if the player ticks it, it should
  decrease the attack of the enemy by that stack, goes down every turn". On you a
  demand billed at its stacks; on an enemy a new sixth side mode, `trigger`: a
  row ticked ANY TIME, the body still standing, that switches the status's combat
  side on for that body (deals X less damage, down to 0). Basic icon ☣; Slay the
  Spire's, Slay the Spire 2's and Mewgenics' poison icons are its unlocks.
  Statuses carry no game credit any more ("since now it's an icon with unlockable
  other icons from games").

- **Timer icon, Slay the Spire 2 icons, per-run Burn and Marked (22 Nov 2026).**
  The badge on anything temporary is the UI's ⏱ in gold, and the stopwatch it was
  is Mewgenics' unlock. Slay the Spire 2's own Strength and Dexterity are unlocks;
  its Ascension icon is the wiki's 128 px original (it was 22 px). Burn is "beat
  the run while skipping or trashing 3 items/upgrades", Marked "get 2
  achievements in one run".

- **Simpler status goals (22 Nov 2026).** No condition carries X: Strength is "on
  a harder difficulty than normal" (+1 Bash), Dexterity "a boss without getting
  hit" (a chest), Speed "in under an hour" (+1 Dash) — "cut the chest reward for
  strength and speed, dash and bash are fine enough" — Burn "skip or trash 3", and
  Marked's price is a random enemy gaining 3 Strength. Every debuff lasts X games
  (the new `Each Game` decrease).

- **Status icons (22 Nov 2026).** The owner: "replace all of the images with icons
  that fit the rest of the icons and then make the current ones unlockable from
  that game". One glyph each, buffs green and debuffs red (💪 ✋ 🪽 🔥 🩸 🎯 💫,
  the owner's picks), drawn at 256 px and shrunk to their exact screen size so
  their outlines stay whole; each game picture is that game's unlock
  (`Cosmetics.status_art`).

- **Locations without the pop-up (22 Nov 2026).** The run's first location is
  previewed on the entrance screen; a difficulty up is a card toast with the
  location's art and the new tier, and its chip glows until clicked. The pop-up
  had landed over the starting gear's chest, and after a difficulty up came after
  the location's bodies had walked on.

- **Nightmare (21 Nov 2026).** The Silent's Rare: destroy any loot, and three
  exact copies of it arrive at the start of the next game.

- **Sticker/Ball and Panzer Deck (21 Nov 2026).** Ported from the upload with
  Into the Breach → Panzer Deck; Hungry Horrors, Into The Grid, Lost For Swords
  and Zoominoes owned. Every kind of research run over both.

- **No hit rule on the deal-room events (21 Nov 2026).** The owner: "I was
  talking about the devil room event as well because batsaac's mechanic already
  integrates getting hit". The Devil and Angel Rooms' `enemy_hp_lost=0`
  Requirement is gone: the bag deals the Devil Room after any game. Only
  Batsaac's own roll still needs a game no enemy took Health in.

- **The deal chance for every player (21 Nov 2026).** The owner: "holding things
  that give devil deal bonus should give it to any player and it should show the
  %. It will trigger as a bonus event after increasing difficulty". A player
  without Batsaac's mechanic who holds Book of Revelations or The Book of Belial
  gets that relic's chance, shown on the same chip, rolled once per difficulty up
  after the game it lands in — whether or not an enemy took Health in it (the
  owner: "get rid of the no hit clause since it should work without it") — for a
  bonus door before the game's event (`DealRooms.roll_item_bonus`, `roll_after_game`). The Book of
  Belial is Charged 3, not 2.

- **Two more devil-pool items (21 Nov 2026).** The owner: "add some more devil
  deal items so that there's theoretically enough". **The Book of Belial**
  (Uncommon, Charged 2, `book, devilish`): +4 Temporary Strength, and Isaac's
  +12.5% Devil Deal chance while held. **Whore of Babylon** (Common,
  `devilish`): +3 Strength and +1 Speed while at 2 Health or less — a new
  `while hp<=2` on `passive_status:` (`ItemData.status_condition`), switched on
  and off by `GameState._sync_conditional_statuses` whenever Health or the relics
  move, and only its own share. The Mark now gives +1 Strength like the Vajra in
  place of its Bash. Art: the wiki's newest sprites. The devil pool is five.

- **Devil and Angel Deals, Batsaac's mechanic (21 Nov 2026).** The owner: "I'm
  ready to start batsaac's mechanic, Devil and Angel deals". The Binding of
  Isaac: Repentance's deal rooms, from the wiki's own numbers
  (`docs/deal-rooms-design.md`). **Two Rare events**, Devil Room and Angel Room,
  shaped like the Arcade Room: the door's picture with Enter / Leave, then the
  statue and 2–4 items (Repentance's layout weights: four is rare). Any player
  can be dealt one, but only after a game in which **no enemy took any of their
  Health** (`enemy_hp_lost=0`); the bag deals the Devil Room and Repentance's coin
  flips decide at the door whether it is the Angel's (first door always the
  Devil's; 50%, +50% for 10 Gold into a Donation Machine this floor; a deal ever
  taken shuts the Angels; leaving the first Devil Room unentered promises one).
  Devil items cost **Max Health by rarity, 2/4/6/8**, all of it when the price is
  bigger, 3 Shields at 0 Max Health; Angel items are free and the rest vanish.
  **Batsaac** (the `Devil and Angel Deals` mechanic) does not draw them: after a
  clean game, never the first, he rolls Isaac's deal chance — 1%, +35% when the
  floor's boss fell that game, +99% when no enemy took Health all floor (a floor
  is a difficulty-up boss's band), ×0.25 / ×0.5 after a recent door, one a floor
  — for a bonus door before the game's own event, with the odds on a chip beside
  his token. Book of Revelations carries Isaac's +17.5% (`deal_chance`, so the
  items sheet's `passive:` now takes a decimal). **Rule change that came with it,
  everywhere:** a run at 0 Health or 0 Max Health lives while it holds permanent
  Shields (`GameState.out_of_health`); a Health bill that runs past the Health
  comes off them, one per point; Max Health floors at 0, Drain included; lethal
  warnings count the Shields. Art: the wiki's original doors, statues and map
  marks. Tests `test_deal_rooms.gd`.

- **Live Stun and Shield numbers in loot text, green and red (20 Nov 2026).** The
  owner: "show the proper amount when factoring dex or power, with green text if
  higher than base and red if lower". `scripts/runtime/LiveNumbers.gd` rewrites
  the applied-Stun ("Apply Stun 1", "Apply 1 Stun") and Shield-gain ("+1
  Temporary Shield") numbers in a piece's prose to what they will land for:
  upgrades, known downgrades (a hidden roll is never shown), Strength and
  Dexterity on you. Upward numbers are `UITheme.SUCCESS`, downward ones `DANGER`. Weapon
  auras ("Gains +1 Stun") are not stun dealt and are left alone. It covers
  everything with such a number: cards, weapons' swings
  (`WeaponSystem.shown_stun`), relics (`LootSystem.item_text`), trinkets, bags,
  pills and potions. The colour shows on every hover card, the drop and use
  modals, the Smelt choice, the shop's card and the relic info card; Buttons and
  the compact relic row get the right number in plain text. Text nothing moved
  is returned untouched. **Rule change, so a `for each` number can be exact:**
  Strength and Dexterity now grow each UNIT of a `for each` clause (Fiend Fire
  under 2 Strength destroying three is (1+2)×3), via a `times` count carried
  beside the unit. Tests `test_live_numbers.gd`.

- **Statuses gain a player combat side: Strength and Dexterity on you (20 Nov
  2026).** The `statuses` sheet has two new columns, `Player Combat` (prose) and
  `Player Combat Effect` (code), which say what a status does to the PLAYER on
  the board, the way `Combat` / `Enemy Combat Effect` already said it for an
  enemy. They replace `EnemyOnly`, which could only say "the player feels the
  enemy side too". So a buff had nothing to give the player, and Marked's
  player cell is now its enemy one written out. **Strength** on you is
  `stun_dealt +{X}`: every stun you cause lands X more, on each body it reaches.
  That covers cards, weapons, scrolls, bombs and items, through
  `GameLoop2.player_stun`. It does not cover the goal hit's 2 Stun, nor a Web
  tile's. **Dexterity** on you is `shields_gained +{X}`: every Shield gain from
  loot lands X more, in either pool, through `GameState.grant_run_stat`, which
  now returns what landed so the log quotes the boosted number. The grant for
  selecting a game, Camp's Brace and Barricade's banking don't count. Both keep
  their player-side goals. The generator holds the Player cell to the
  player's own fields. Sheet edit:
  `tools/oneshots/_statuses_player_combat_setup.py`. Spec §13.4, manual updated.
  Tests in `test_statuses.gd` and `test_card_system.gd` (Iron Wave grows both
  halves).

- **Three Isaac relics for the angel room (20 Nov 2026).** All tagged `angelic`
  and in the `angel_room` pool. **Book of Revelations** (flash Isaac, Rare,
  Charged 3, +1 Shield that stays) was already on the sheet and only gained the
  tag and the pool. **Habit** (flash Isaac, Common): whenever Health is lost, +1
  Charge to a random chargeable relic or loot. **Sacred Orb** (Rebirth,
  Legendary): every random relic that would come up Common is rerolled until it
  is not; Uncommons are left alone (Isaac's 25% Uncommon reroll is dropped, the
  owner's call). Its flag `reroll_low_rarity` was in the grammar with no relic
  carrying it, and only chests read it; the rule is now `Data.orb_filter`, which
  every random relic draw passes through: chests (tagged ones too), shop shelves,
  an event's random relic, the Relic Trader's offers and Calling Bell's Common.
  A pool of nothing but Commons is kept whole. Tests `test_angel_relics.gd`. Art
  is the Isaac wiki's 32px collectible icons.

- **The Round Tea Party and Royal Poison, from Slay the Spire 2 (20 Nov 2026).**
  A Common event for the late difficulties (`High, Insane`, Spire's Act 3), dealt
  only with 3+ Health, in Spire 2's own words. **Enjoy Your Tea** heals to full
  and pays **Royal Poison**, an Event relic: "At the start of combat, Lose 1
  Health" — Health loss, so no Shield stops it (Spire: lose 4 HP). **Pick a
  Fight** costs 2 Health for a random relic (Spire: 11 HP); the 3-Health gate
  (Spire: 12) means it can never kill. Pick a Fight's two pages are one Result.
  Tests `test_round_tea_party.gd`. Art is the Spire wiki's originals
  (`StS2 Round Tea Party.png`, `StS2 RoyalPoison.png`).

- **Padding, from Brotato (20 Nov 2026).** An Uncommon relic: "Gain +1 Max
  Health, and +1 Max Health for every 10 Gold you have" (Brotato's is +3, and +1
  per 80 Materials). Live, as in Brotato: more Gold adds EMPTY Max Health, and
  spending below a step takes it back, Health above the new max with it.
  `GameState.set_gold` now recomputes the relic bonuses when an owned relic
  `scaling`s off Gold (`scales_with`), and a purse in debt counts as 0 rather
  than taking Max Health away. **It shows what it gives**: a red "+3" pip in the
  relic's corner on the strip (`PackStrip.scaling_badge`, the counter pip's
  shape) and "Giving +3 Max Health right now." on its hover, both read off
  `GameState.scaling_now` — the same sum the Max Health itself comes from.
  Tests `test_padding.gd`. Art is the Brotato wiki's `Item padding.png`.

- **Structures, from Backpack Hero (20 Nov 2026).** Four trinkets
  (`docs/loot-passives.md` §21). **Brick** (Common), **Brick Wall** (Uncommon,
  two wide) and **Roof** (Rare, two wide) are tagged `structure` and pay +1
  Temporary Shield at the start of combat for each structure beside them (Brick),
  beside or diagonal (Brick Wall), or anywhere under them (Roof, turned with the
  piece and marked with an arrow). **Masonry Tools** (Legendary) adds a Brick to a
  random empty cell of its row whenever a game ends. New `gain_stat` sources
  `of=structures_beside|structures_around|structures_below`
  (`LootPassives.structures_counted`) and verb `place_in_row`; tests
  `test_structures.gd`. Art is the Backpack Hero wiki's original sprites.

- **Iron Wave and A Note For Yourself, from Slay the Spire (20 Nov 2026).**
  - **Iron Wave** is a Common Ironclad attack card: "Gain +1 Temporary Shield
    and Apply Stun 1 to an Enemy". Its Upgrade Type is **Shield, Stun**, so each
    upgrade grows both (`docs/loot-passives.md` §19).
  - **A Note For Yourself** is an Uncommon event: *Take and Give* hands over the
    card an earlier run left in the note, Iron Wave the first time as in Spire,
    and the player picks a card in the pack to leave for the NEXT run, upgrade
    kept. The note is saved with the profile (`GameStats.note_card`), not the run.
    It is only dealt to a run carrying a card that may leave the pack (the new
    `cards` Requirement stat), and its button names the card waiting (`<note>`).
    New verb `note_for_yourself`; tests `test_note_for_yourself.gd`. Both
    pictures are the Slay the Spire wiki's originals (`Red-IronWave.png`,
    `Event-SelfNote.png`).

- **The map comes back to the run, with a switch; the floor in the Full Inventory (20 Nov 2026).**
  - **🗺 Map opens on the Optimal Path with an "Optimal path | Full map"
    switch on top**, and Full opens the owner's drawn map on its own with the
    same switch back (`Overworld2.open_full_map`, `AtlasView.map_mode_toggle`).
    The offering's Optimal Path button and each card's preview carry it too.
  - **All games | Owned games on the full map, Owned by default.** Owned leaves
    every unowned game, its lines and any rift with an end on it undrawn and
    unpickable (`AtlasView.hidden`), except the run's own road and its two
    anchors. The choice holds between openings.
  - **The map's info lines are gone; the header strip says it instead.** The
    road walked across the top of the page now ends, far right and set apart,
    on the Amulet: ringed gold with a 🏆 and "N steps" before it. Every cover on
    the strip shows the game's profile on hover (`GameProfile.gd`, the map's game
    card without its buttons).
  - **Rifts are seams on the drawn map**: a dashed teal curve between the two
    games a rift joins, with a swirl badge naming the rift game. **Each curve is
    chosen to cross as few boxes as it can** and to stay on the paper, from a
    range of bows and leans (`AtlasView.rift_curves`). **Click a rift** for its
    card: the rift game's profile, the games it joins, Play and Steam.
  - **The box under the cursor lights up** — tinted, ringed and haloed in the
    pick colour — and the map's card starts under the switches and scrolls
    inside the map.
  - **Thinner arrows** on the drawn map: the route road, its chevrons and the
    lines' arrowheads.
  - **Full Inventory shows the floor**: every piece lying on the board, which
    drags into the pack (a full pack trades) or back down from it. Using a piece
    there keeps you there unless it is aimed at the board or teleports you.
  - **Buying loot with a full pack puts it on the floor** of the board rather
    than refusing (`ShopSystem._stow`); a new game still clears the floor.
  - **The game-beaten page always fits**: its middle scrolls and Continue is
    pinned. It no longer says who is still following. Reward screens say "Take".

- **A run's Atlas is the owner's hand-drawn map (19 Nov 2026).**
  - **The map you open during a run is `tools/Roguelikes.drawio`**, exactly as
    drawn: every game a white box with its name, at the place and size the
    owner gave it, black lines for influence and blue for sequels and same
    studio, each with draw.io's arrowhead, and the grey year rules with their
    years. The cave shape is the owner's.
    - The run's roads, the You are here and Amulet markers, search, the jump
      buttons and the bash and transmute marks all work on it as they did on the
      stars.
    - Hovering a box puts up the game's card with its art. It stays on the last
      game you hovered so you can reach its buttons, and a click pins it.
    - Games the run can't enter are greyed where they stand rather than
      removed.
    - **No letter outside its box.** The boxes were sized for draw.io's
      Helvetica, and this game's font wraps differently, so each name is
      measured into its box and shrunk until it fits, width and height both. If
      it can't fit at a readable size, the box is left without its name.
    - **Lines stay off the boxes.** Lines are drawn under the boxes, as in
      draw.io, and the run's route follows each drawn line exactly rather than
      cutting centre to centre, so it can't clip a box the line avoids. The
      bake lists every line that passes through a box other than its own two.
      On 19 Nov there were two, both for the owner to move in the drawio:
      Angband → Zorbus over Ancient Domains of Mystery, and Torneko's Great
      Adventure → House of Necrosis over Shiren the Wanderer GB.
  - **It looks like an old parchment map** (the owner's pick, so it doesn't sit
    on the game's dark screens as stark white). The map is a sheet of aged paper
    the size of the drawing, with a margin, browned edges, a dark frame and a
    shadow, lying on the game's background and moving with the map. draw.io's
    black ink is brown, its blue lines a faded ink blue, its grey year rules
    faint brown, and the boxes lighter cream cards. The edges brown in a
    smooth gradient over 8% of the sheet, a paper grain (blotches, fibres and
    specks, made once and tiled at a fixed screen size so it pans with the paper)
    lies over it, and the lines are pen-thin (0.7 to 1.5 px; the orange route
    keeps its width).
  - **The Collection keeps the computed constellations and the Tree**, with
    their filters.
  - **`tools/bake_drawio_map.py`** reads the drawio into
    `data/atlas_layout_map.tres`. It refuses a box or a line the sheet doesn't
    have, and lists, without failing, anything on the sheet that isn't drawn
    yet. CI checks the bake is current, and its map report now reads the live
    drawio rather than the old `Roguelikes.drawio6.svg`.
  - `test_atlas.gd` names the computed sky it tests; `test_drawn_map.gd` covers
    the new map.

- **Seven new games, and the map and the sheet agree exactly (the owner's
  upload, 18 Nov 2026).**
  - **The games**: Deadly Days: Roadtrip, Func Key, March of the Living, Near
    Mint, Ovis Loop, Stella Sora and Void Crew join `data/games/` with their
    covers and eleven connections, 1,014 games and 1,658 connections in all.
    Stella Sora's proof clip is converted to `.ogv` and the MP4 is gone; the
    other six proofs came as pictures.
  - **Rodney starts with a Scroll of Identify.** The sheet's `1 Scroll of
    Identify` was refused by the character generator, which read a named piece
    only without a count. It reads `N <name>` now as N copies.
  - **Map Calc's formulas were re-laid** (`map_calc.py`): Excel had saved all
    148,000 of them in a form `--check` doesn't recognise. The formulas mean
    the same thing.
  - **The sheet's side of the map check.** `check_map_sync.py` found five
    lines whose type the map and the sheet disagreed on. The owner settled
    them: Hack → NetHack, Caveblazers → Wildfrost and both Cataclysm forks are
    Dev/Series on the sheet now, as the map draws them
    (`tools/oneshots/_connections_dev_series_from_map.py`). The map's side
    (five undrawn games, Rogue → Beneath Apple Manor, Fatal Labyrinth → Dragon
    Crystal's colour, two loose lines) the owner redrew by hand on 19 Nov, and
    `check_map_sync.py` reads that drawing clean: 1,014 games, 1,658 lines, 170
    Dev/Series on both sides.
  - **More room on the map** (`tools/oneshots/_map_widen_ruler.py`): the year
    labels and the two era captions moved left to make room (1,000, then 2,000, then
    5,000 more after the owner's second redraw: 8,000 in all), and each year's grey
    ruler line is now one straight line, attached to nothing, from its label to
    1,000 px past the rightmost box. 2021's ruler had been two pieces and
    2024's three, two of them attached to RollScape, so moving that box bent
    the line. No game box or connection moved. `RoguelikeMap.svg` is exported
    from it again at the owner's settings.

- **Credit Card, and To the Moon at Balatro's rate (the owner, 17 Nov 2026).**
  - **Credit Card** is a new Uncommon Balatro joker, using Balatro's own art.
    While you carry it, shop purchases and gold rerolls can take you down to
    -20 Gold (`gold_debt 20`, `GameState.gold_debt_limit`). Nothing outside a
    shop takes Gold below 0 or makes a debt deeper, and losing all your Gold
    doesn't clear what you owe. Gold you gain pays the debt down, and the debt
    stays if the card leaves. The shop's purse shows "(credit to -20)" and
    turns red while you're in debt.
  - **To the Moon** pays 1 Gold for every 5 you hold when you win a game (it
    was every 3), and pays nothing while you're in debt.

- **Upgrade Types for cards, charges picked one at a time, Lord's Parasol gone
  (the owner, 17 Nov 2026).**
  - **The `cards` sheet's new `Upgrade Type` column** decides which cards an
    Upgrade can grow, and what it grows: Stun, Shield, Charge, Potion, Loot,
    Destroy (`LootUpgrade.grows`, `docs/loot-passives.md` §19). Cards marked N/A
    can't be upgraded, the Power cards included. That covers Shrug it Off,
    Second Wind, Stack, After Image (through its trigger), Bloodletting,
    Offering, Alchemize and Prepared, as well as the attacks.
  - **Retro Bat's roll** now reaches every card with an Upgrade Type. A
    downgraded Shield card takes Shield away, down to none. Stun below 0 does
    nothing; the other types stop at 0.
  - **An upgraded unidentified piece reads "Cleave +1?"**: the upgrade is shown,
    and the "?" is the roll still hidden.
  - **Bloodletting and Offering** ask once per charge, so the charges can be
    spread across several things or all go on one. Only things with room are
    offered.
  - **Base numbers:** Bloodletting gives 2 charges (it was 4). Prepared destroys
    1 loot and gives 1 card (it was 2 and 2). The owner rewrote both
    descriptions, and the Effect cells now match them. Upgrades give the bigger
    numbers back.
  - **Lord's Parasol is removed**: its row, `.tres`, art, the `shop_sweep`
    flag and `ShopSystem.sweep`. Two Boss relics are left.
  - **Retro Bat's "Unidentified Weapons" is now "Unidentified Equipment"**
    (id `unidentified_equipment`), since it rolls every upgradeable card too.
    Tests check that every card with an Upgrade Type is found rolled, and that
    a downgraded After Image gives nothing at -1 and takes a Shield for each
    card at -2. A hidden minus still counts and is learned when it fires, and a
    lifted curse holds it at 1.
  - **A Brotato fruit Hunger icon** (`images2.0/icons/Hunger/Fruit_Brotato.png`,
    the wiki's 128px original "Chal fruit").

- **Sunken Treasury and Greed, from Slay the Spire 2 (the owner, 15 Nov 2026).**
  A Common event at every difficulty, with Slay the Spire 2's own prose. Two
  things are left out: the wiki's footnote, and the "greedy thought" lines
  written for each of Slay the Spire 2's characters.
  - **First Chest** is +5 Gold.
  - **Second Chest** is +25 Gold and **Greed**, a new curse card.
  - **Greed** is Eternal and does nothing else: it takes a slot and can never be
    destroyed or lifted, like Curse of the Bell. It is not dealt at random; this
    event is its only source.

- **This or That?, from Slay the Spire 2 (the owner, 15 Nov 2026).** A Common
  event at every difficulty, whose prompt and results are Slay the Spire 2's
  own words. **This** is −1 Health and +5 Gold, a fixed amount where Slay the
  Spire 2 rolls 41–68. **That** is the Clumsy curse card and a small chest,
  matching what you chose for Big Fish's Box.

- **The Divine Fountain, from Slay the Spire (the owner, 15 Nov 2026).** A
  **Rare** event at every difficulty, with Slay the Spire's own prose.
  - **Drink** lifts every curse that can be lifted: Destroyable curse cards leave
    the pack, and cursed weapons lose their curse but stay. Eternal curses (Curse
    of the Bell) stay, as in Slay the Spire. This is Scroll of Remove Curse's
    "all" mode, now public as `ScrollSystem.lift_every_curse`.
  - **Leave** does nothing.
  - **When it turns up:** only while you carry a curse Drink can actually lift.
    The new `curses` Requirement stat counts Destroyable curse cards and cursed
    weapons.
  - **For authoring:** the new token is `lift_curses`.

- **Old Beggar, from Slay the Spire (the owner, 15 Nov 2026).** A Common event
  at every difficulty, with Slay the Spire's own prose. **Offer Gold** costs 6
  Gold. Instead of removing a card, the beggar takes away **one non-boss enemy**,
  which the player picks on the board. It simply stops following you: no defeat,
  no gold, no drop, and its goal leaves the checklist. **Back** returns you to
  the event with nothing paid. **Leave** does nothing. The event isn't dealt
  without 6 Gold and a non-boss enemy on the board.
  - **New for authoring:** the `remove_enemy` token and the `enemies`
    Requirement stat.
  - **Event picks are now one flow:** a button that asks "which" runs its pick
    where the things are, in the pack for the Forge or on the board for the
    Beggar. While the pick is open, the whole event layer steps aside.
  - **Board picks can be backed out of:** `begin_board_pick` now honours a Back
    (`on_cancel`) the way the pack pick does.

- **Forgotten Altar and Bloody Idol, from Slay the Spire (the owner, 15 Nov
  2026).** The first **Uncommon** event, dealt only at **High** difficulty and
  above, whether or not the Golden Idol has turned up. (It first shipped gated on
  the Golden Idol event; the owner lifted that, and the `after <Event>`
  Requirement clause it needed was removed with it.) Its prompt and results are
  Slay the Spire's own words.
  - **Offer: Golden Idol** trades the Golden Idol for the **Bloody Idol**, an
    Event relic that heals 1 Health whenever you gain Gold and pays no bonus
    Gold.
  - **Sacrifice** is +1 Max Health, then the loss of 35% of Max Health
    (Slay the Spire's Ascension 15 price; the owner raised it from 25% "so it's
    a little rougher").
  - **Desecrate** gives the Decay curse card.

  Without the idol, Offer is shown **locked**, reading "Requires: Golden Idol",
  as in Slay the Spire. This is a new kind of gate, `needs item <id>`; every
  other gate still hides its button. There is also a new token, `lose_item
  <id>`. **One fix for every event:** a button's `{…}` amounts are now all worked
  out before any of its effects land, so a press charges exactly what the
  button quoted. Before, a gain followed by a percentage cost could charge a
  point more.

- **Big Fish, from Slay the Spire (the owner, 15 Nov 2026).** A Common event,
  dealt at every difficulty, whose prompt and results are Slay the Spire's own
  words (the prose keeps the game's "Max HP"). **Banana** heals a third of Max
  Health, rounded down as the original rounds it, and never less than 1.
  **Donut** is +1 Max Health. **Box** is a small chest and the Regret curse card.
  The owner chose the chest over a relic handed straight over.

- **The Ominous Forge and Warped Tongs, from Slay the Spire, and Upgrade (the
  owner, 15 Nov 2026).** **Upgrade** is new: +1 Stun on an attack (a card tagged
  `attack`) or a weapon, stacking with no cap. On an attack it raises every Stun
  clause's own number before `per` multiplies it, so an upgraded Fiend Fire is
  Stun 2 for each piece destroyed. It is kept on the pack entry (`stun_bonus`,
  the key Scroll of Enchant Weapon already wrote), and an upgraded attack now
  wears a "+1" the way a weapon does. The rule is `scripts/runtime/LootUpgrade.gd`
  (`docs/loot-passives.md` §19). The **Ominous Forge** is a Rare event whose
  prompt and results are Slay the Spire's own words. **Forge** upgrades 1 loot,
  which you pick in the pack (Back returns to the event). **Rummage** gives
  **Warped Tongs** and the Pain curse. **Leave** does nothing. The event is not
  dealt until you carry an attack or a weapon (the new `upgradeable` Requirement
  stat). Warped Tongs, an Event relic, upgrades one random attack or weapon at
  the start of every game, for that game only. The new reward token is
  `upgrade_loot [N] [pick|random] [run|game]`. A weapon's hover says
  "Upgraded: +N Stun" where it said "Enchanted".

- **Decay, Pain and Regret, from Slay the Spire (the owner, 14 Nov 2026), and
  Normality without the verbs.** **Decay** deals 1 damage at the end of every
  game, at the step Burn's bill lands, so the game's shields can still block it.
  **Pain** costs 1 Health every time loot or an active item is used. **Regret**
  costs 1 Health at the end of every game per 2 pieces of loot in the pack and on
  the board. All three are random. They ride two new hooks, `game_ending` (not
  on an escape) and `action_taken`, and two new parser words, `take_damage` (it
  used to drop its amount) and `lose_hp_per_loot`. **Normality** no longer
  counts Bash, Dash, Push, Transmute, Scramble or Bombs: only loot and active
  items.

- **Clumsy and Normality, from Slay the Spire (the owner, 14 Nov 2026).** A third
  keyword, **Ethereal**, means a curse goes away after 3 games, win or lose. Its
  square counts them (`1/3`). **Clumsy** is Ethereal and otherwise only takes a
  slot. **Normality** allows 3 usable actions per game while it is carried. As
  the owner answered when asked, these count together: relic actives and any
  pack loot (wand zaps and weapon swings included); the board verbs counted too
  until the entry above took them out. A fourth is refused before anything is
  spent, and the pack's Use buttons and the relic strip grey out. Both are in the
  random deal. The art is the wiki's release cards (678×874).

- **Two new curse cards from Slay the Spire 2 (the owner, 14 Nov 2026).**
  **Guilty** leaves on its own after you defeat 5 enemies, and its square
  counts them (⚡3/5). **Debt** costs 2 Gold after every game you finish, win or
  lose. Both are in the random deal. **Poor Sleep** no longer is, and Curse of
  the Bell never was. The parser learned `remove_self` (a piece takes itself out
  of the pack) and `lose_gold`. The art is the wiki's full-card originals
  (734×916).

- **Curses are cards now (the owner, 14 Nov 2026): "get rid of curse goals.
  These curses will now count as cards (not available in the basic loot
  drop)."** The curse GOAL — a checklist row you tried not to complete, which
  spawned an enemy when you did, on a three-game or permanent timer — is gone,
  with its rows, its clock and its bill. A curse is a passive **card** that takes
  a cell of the pack. Whatever handed one out before still does: Punch Off,
  Golden Idol, Unrest Site, the Golden Monkey, the Calling Bell, Amnesia, the
  Hexer and the Lacerator. **It is placed on a loot modal that has no Skip**, so
  a full pack has to use or bin something to make room. **No curse can ever be
  binned** or taken out of the pack: it can't be put down on the board, traded
  for a floor piece, paid as a price, stolen or smelted. The `curses` sheet is
  now `Curse | Type | Game | Description | Effect | Keywords | Tag | Image`:
  `Type` is `Card` for all three (a cursed weapon from Retro Bat's unidentified
  weapons counts as a curse too, as a weapon rather than a row), and the rules
  are **keywords** the card says out loud: **Unmovable** (can't be moved) and
  **Eternal** (can't be destroyed). **Curse of the Bell** is Eternal (not even
  the Scroll of Remove Curse lifts it); **Poor Sleep** is Unmovable, locked in
  the cell it was placed in along with its bag; **Injury** has neither. The three curse rows
  left `goals`, and `apply_goals_sheet.py` no longer writes `curses`. Rules in
  `docs/loot-passives.md` §18; tests in `test_curse_cards.gd`.

- **The owner's upload of 14 Nov 2026, and three things asked for with it.**
  *Novus Orbis* joins the chart with two connections (Slay the Spire, The
  Binding of Isaac). The `players` sheet lost its `Description` column, and the
  picker its line. A new **`mechanics` sheet** beside it holds each mechanic's
  name and sentence (`MechanicData`); a player's `Mechanics` cell is any mix of
  its rows, and a name it does not have is refused. **The Abandon Hat is an
  achievement**: a row of `achievements` under a new `Hats` tab, so the number
  of escapes and its sentence are the sheet's, and the Achievements screen
  lists it. **Minä and Zoe level up into a verb again** (+1 Transmute, +1
  Dash): the owner wrote both back into `Reward`, and the generator that
  refused a verb for a day reads one again.

- **Hats, worn by the players (the owner, 14 Nov 2026)**, the way Super Auto
  Pets' pets wear them. All 88 of its current play-to-unlock and bought hats,
  mirrored to face the players' way, are Super Auto Pets' rank-up rewards; the
  Abandon Hat is earned by escaping five games in a row in one run. Each player
  has a spot for one on the `players` sheet (`Hat`), placed by the
  owner: Batsaac's flat on his head, Retro Bat's on his right ear, tilted 35°; the hat is composed into the picture (`HatArt`), so the
  picker and the hero on the board show it. The header's small token stays bare. Chosen on a
  new Hats tab in Customization or in a strip on the player picker, with No hat
  and 🎲 Random (`docs/customization.md` §7).

- **Everything drawn small looks clean: mipmaps project-wide (the owner, 14 Nov
  2026).** Every picture is imported with mipmaps and smoothed art draws with
  them, so a big cover or portrait shrunk into a card is averaged instead of
  sampled: covers' lettering (Source of Madness, Angband) and thin outlines no
  longer break into dots. Pixel art is unchanged. A checkout from before this
  needs one reimport (see CLAUDE.md).

- **Hunger is five icons, and an icon kind (the owner, 14 Nov 2026).** The word
  and the bar in the header are five Hunger icons, full or a ghost. The basic one
  is a 🍗 drawn in Hunger's amber (`tools/build_hunger_art.py`); three to earn,
  picked by the owner from fifteen researched: Mewgenics' Food, Vampire
  Survivors' Floor Chicken and Loop Hero's Food Supply.

- **The player's token in the header (the owner, 13 Nov 2026)**, just left of the
  character's. Retro Bat's is its own sprite; Batsaac's is his face, cut out of
  the painting as a circle and stored at twice the chip so it shrinks cleanly
  (`images2.0/players/Icon/`, `PlayerData.icon`).

- **The board shows the player; the character rides on it (the owner, 13 Nov
  2026).** The hero frame draws the player's art, with the character's icon in a
  gold-ringed circle at its top-left (`CharacterBadge`); hovering the circle opens
  the character's card — full portrait, level and Health, level-up goal and
  reward, starting gold and loot. The basic player, with no art, keeps the
  character's portrait as before. **Batty is Retro Bat** (its art trimmed to fill
  the frame), and **Batsaac** — the crying bat from `images2.0/custom/` — is the
  third player, with no mechanics yet.

- **Players: the first pick of a run (the owner, 13 Nov 2026).** A run is now
  a PLAYER and then a character (`docs/players-design.md`). The player carries
  the run's mechanics and holds the Fracture ladder; the character keeps its
  level-up goal, Health, gold and starting loot.
  - **Two players.** Basic is the game as it is (no art yet: its card says
    "Basic"). Batty — original 24×24 pixel art — brings Hunger and Unidentified
    Weapons, and unlocks after beating 20 different traditional roguelikes (a
    new `Players` tab on the Achievements screen).
  - **Fractures are per player.** The row moved to the player select; the
    basic player inherits the best level any character had reached, and a
    character keeps only its 🏆's number and its XP.
  - **Characters give no stats.** The starting verbs and the Random points are
    off the `characters` sheet, and level-ups lost their verb gains (Isaac,
    Manager, Minä, Zoe). Minä's and Zoe's level-ups now pay nothing past the
    level itself.
  - **Hunger**: 3 to start, 5 at most, −1 per game handed in; at 0 every game
    handed in and every run lost costs 2 Health. Any potion drunk is +1, and
    Eat (beside the bar, top left) destroys a food relic or piece for +1.
  - **Unidentified weapons**: a found weapon is −2..+2 Stun, "Hero Sword +?"
    until its first swing or a Scroll of Identify. A known minus is cursed and
    pinned where it sits in the pack until a curse is lifted, which also holds
    its Stun to at least 1.

- **The shield is a basic icon, and the old one is Brutal Orchestra's (the
  owner, 13 Nov 2026).** A shield is 🛡 now: written as the glyph where it was a
  ◆ (an enemy's shield badge, the inventory, a blocked hit), and drawn as that
  same glyph where shields stand as pictures (`images2.0/general/Shield.png`,
  made by `tools/build_shield_art.py`). The pixel shield it replaces is a shield
  icon to earn from Brutal Orchestra, the ninth icon kind; a worn one is on the
  pips, the chip, the Camp and the OBS overlay too (`Cosmetics.shield_art()`).
  Brutal Orchestra's coin joins the gold icons. The glyph fonts are rebuilt: 🛡
  in, ❤ out.

- **Health, damage and gold icons (the owner, 13 Nov 2026).** Three more icon
  kinds on the Customization screen. To earn: Wildfrost's heart and sword, The
  Binding of Isaac's heart and sword, and Rebirth's sword; for gold, the Penny
  from The Binding of Isaac and from Rebirth, the gold of Super Auto Pets, Slay
  the Spire and Slay the Spire 2, and Vampire Survivors' coin.
  - **One heart.** The player's Health was ♥ and an enemy's ❤; both are ♥ now,
    so one worn Health icon is your heart and every enemy's.
  - **⚔ is damage only where a node says so** (`Cosmetics.as_damage`): the
    board's damage badge, the game card's stat pair and the enemy card's Damage
    row. The swords of "beaten", the Combat button and the weapons tab stay.
  - The board measures a body's badges as they will stand with a picture in
    them (`Cosmetics.roomed`), so they still fit the body's width.

- **Risk of Rain's chests (the owner, 13 Nov 2026).** One unlock, three
  pictures: the Small Chest for a Small chest, the Large Chest for a Medium, and
  the Golden Chest for a Large or a Huge, and for a boss's, being the set's
  highest. The wiki's files are the sprites doubled; they are stored at their own
  size.
  - **A one-in-ten failure of the Title Letters tab's test is fixed**
    (`docs/test-flakes.md`): the threaded letter loading raced the main thread's
    own textures in the headless renderer. `TitleLetters.request` is skipped
    there; a real window loads on threads as before.

- **Slay the Spire's chests, and a rung for a boss's chest (the owner, 13 Nov
  2026).** One unlock, four pictures: Small for a Small chest, Medium for a
  Medium, Large for a Large or a Huge, and the Boss Chest for a boss's chest and
  nothing else. A boss's chest is level 4 on a chest set's ladder
  (`CosmeticCatalog.BOSS_CHEST`), read off the chest itself: one offering only
  boss relics (`ItemDropModal.is_boss_chest`). A set with no boss picture draws
  its highest, so a boss's chest in Enter the Gungeon's set is the A chest.

- **Chest icons, the fifth icon kind (the owner, 12 Nov 2026).** A worn chest
  icon stands in for every 🎁, like the key, bomb, trophy and Luck icons
  (`images2.0/icons/Chests/`, `Cosmetics.GLYPHS`). Four to earn: The Binding of
  Isaac's, Rebirth's, Vampire Survivors', and Enter the Gungeon's.
  - **Gungeon's is four pictures and one unlock.** Its D, C, B and A chests are
    the Small, Medium, Large and Huge chest: a chest set's `_<lo>-<hi>` range is
    the chest's SIZE where a difficulty set's is the Fracture, so the drop
    window's gift passes its own rung (`glyph_level`), and the "N Chests"
    heading and the report's chest sum pass their biggest chest's. A 🎁 nobody
    sized is the smallest; only the trophy falls back to the run's Fracture.
  - **A set of several icons shows all of them on the hover.** Its tile on the
    Customization screen has room for one picture, so Gungeon's chests and Risk
    of Rain 2's difficulties now hover as a card with every picture, each over
    its name and when it is drawn (`CustomizeScreen.set_hover`, `HoverCard`'s new
    `gallery`); silhouettes while locked. Every tile there is a `HoverButton`, so
    the rest hover in the game's own box rather than the stock grey tooltip.

- **Follow-ups to the playtest pass (the owner, 12 Nov 2026).**
  - **The white boxes in the mini loot inventory were pills and potions.** Their
    art is `load()`ed afresh on every ask with nothing holding it, a draw command
    keeps only the texture's RID, and the texture was freed as `_draw` returned,
    so its cell came out blank white. `LootWindow.MiniPack` now holds what it drew.
  - **Worn icons are drawn without the chop** (`UITheme.fit_art`). A big picture
    in a line of text (Mewgenics' 330px Luck icon at 18px) goes through a
    mipmapped copy made once (`smooth_copy`) rather than being point-sampled;
    pixel art stands at a whole multiple of its own size rather than at 1.2x.
    The Customization tiles use the same copy for looks much bigger than a tile.
  - **Open Shop is at the bottom right of the game-choice panel**, beside the
    verb chips, and is the only thing that says Shop or Open Shop. The bar on the
    board's DIFFICULTY strip is numbers only and is not pressed.
  - **The timer is off the page for now** (`Overworld2.timer_on_page`). The
    clock, its pause button and the splits list are still built; `RunTimer`
    still counts for Camp, saves and the OBS overlay's own clock.
  - **Play is the top of the play panel**, the panel's width, and the cover under
    it is drawn at the height of the Lost a run strip: about 40px more for the
    checklist. The checklist's two-column and shrink-to-fit now apply only while
    a game is in play; the Goals list between games keeps its scroll.

- **A playtest pass (the owner's list, 11 Nov 2026).**
  - **An upgraded weapon wears its +X.** A weapon that has gained Stun for the
    run (Scroll of Enchant Weapon today) is named "Wooden Sword +1" everywhere a
    piece is named, and its tile carries a `+1` chip on the art's top-left corner.
    `WeaponSystem.plus_of` is the one number both read, so the next way to upgrade
    a weapon only has to add to it.
  - **A shop is walked into between games, never during one.** The shop bar left
    the header for the board's DIFFICULTY strip, where it is a meter while a game
    is in play. The way in is the 🛒 button beside *Choose a Game*: `Shop` at a
    game with one, `Open Shop` at a game without when the bar is full
    (`Overworld2.can_shop_now`, `press_shop_bar`).
  - **The haul screen says what has not been taken.** A playtester left items on
    it. A gold notice beside the way out now names what is unclaimed ("1 chest to
    open · 2 pieces of loot on the table"); the way out is a neutral plate until
    nothing is, does not hold the keyboard focus until then, and its first press
    with something unclaimed asks ("Leave it behind?") and flashes the chest and
    the table rather than leaving (`PostCombatScreen.press_exit`).
  - **The checklist fits before it scrolls.** A list longer than its room flows
    into a second column (`ChecklistFlow`), and past that is drawn smaller, down
    to half size, so every row is on screen while a game is played
    (`Overworld2._fit_checklist`). The scrollbar remains only past that floor.
  - **Luck icons.** A fourth icon kind beside keys, bombs and the trophy:
    `images2.0/icons/Luck/` stands in for every 🍀 (Mewgenics' and Rebirth's).
  - **Two games:** Hell Wait (Balatro, Buckshot Roulette, Inscryption) and
    Chivalware (One Step From Eden). The uploaded workbook predated Charon's
    steal 3 → 4 below, so that cell was put back to 4 rather than reverted.

- **A second pass (the owner's list, 12 Nov 2026).**
  - **Loot on the ground goes on the rewards table.** The report sweeps the
    floor onto the haul screen as it opens (`Overworld2._open_post_game`), and a
    piece not taken there is gone. This reverses the 28 Oct rule, under which
    the floor outlived the report and was reached through the ⚔ Combat button.
  - **The keepers' own prices follow the 4/6/9/13 ladder.** Every keeper's shelf
    already priced off it; the three numbers that are a keeper's own had not
    moved: Charon's steal 3 → 4 (the sheet,
    `tools/oneshots/_shopkeepers_charon_steal_four.py`), Jimbo's pack 4 → 5
    (`ShopSystem.PACK_PRICE`), Furcifer's first reroll 1 → 2
    (`ShopSystem.GOLD_REROLL_BASE`). `test_shopkeepers.gd` now holds every
    keeper's shelf to the ladder.
  - **Customization: Random is the first tile**, then the default, then the looks.
  - **A body of more than one cell lights as one outline** under the mouse (and
    when picked), not a ring per cell.
  - **The menu's glow sits behind its letters.** On Play, Extras and Settings it
    was one icon's width to the right: the glow is moved right with the word and
    then added the word's position again.
  - **The title's letters are loaded behind the menu.** A click on the title
    drew it again and read each new letter off the disk inside the click, with
    nothing kept. `MainMenu._warm_letters` asks for the whole available pool on
    a thread as the menu opens and `TitleLetters` keeps what it loads. A hard
    freeze did not reproduce in ~2,700 scripted re-rolls; this removes the only
    disk work a click did.

- **A layout pass on the run page (the owner's list, 11 Nov 2026).**
  - **The pack panel is two inventories.** Items on the left, and at the right a
    small picture of the loot pack in its real shape (`LootWindow.MiniPack`)
    where the purple Loot bar used to be. Clicking it opens the loot window;
    **Full** beside it opens `FullInventory`: every item by name, the pack,
    stats, resources, statuses and curses, and the character and level.
  - **Bomb and Push stand under the portrait**: an icon and the number, hidden at
    zero, with the name, picture and count on the hover. Push's icon is 💨.
  - **The Fallen is a tab of the History**, not a button over the grid. The bar
    over the grid now only exists while a verb is armed.
  - **A body's statuses are an arrow**: ▲ for any buff, ▼ for any debuff. The
    hover names them and carries a 112px picture of the body. The `!` for an
    ability is gone from the board.
  - **A swing flashes** the squares it hit (0.32 s) and leaves nothing lit.
  - **Completed Game and Escape share a row**, which gives the checklist the
    height of a button.
  - **An item in a chest wears its charges** (⚡N on its art).
  - **Mysterious Mask asks at once**, over a game in play or the haul screen.
  - **A chest bought on the location screen opens above it** (Dark Room, The
    Chest) instead of under it or after the game.
  - **A machine that bursts breaks on screen and goes.** A Blood Donation
    Machine that paid out stayed open with live buttons when a second machine
    stood beside it. Also fixed: the machine card's Health handler errored on
    every `hp_changed` (it took no arguments; the signal sends two).
  - **Fracture levels in the character picker** no longer lose their number
    under the mouse, and are spelled from the title digits the player has
    unlocked (`TitleLetters.available()`).
  - **The Title Letters tab** built 609 tiles and loaded their pictures inside
    the click, 2.6 s measured. Pictures load on a thread and are kept
    (`TitleLetters.request`), tiles are built a slice a frame, and a switch
    repaints in place. The click is 30-80 ms.

- **The game fits the monitor it opens on.** The window used to open at
  2560x1440, which is also the size Godot's editor Game view runs the project
  at — so on any screen under 1440p the page hung off the right and bottom with
  the Settings button out of reach. `project.godot` no longer overrides the
  window size: it opens at the 1280x720 canvas and `Settings` grows it to fill
  the screen. And the window-fit clamp now lets the screen win over its
  1280x720 floor (the page is stretched, so a smaller window shows all of it,
  smaller), which also stops the bottom of the page hanging off a 1366x768
  laptop with a taskbar.

- **Exit Game is Quit Game**, and two small faults in the new menu are fixed:
  keyboard focus now moves into the list Play or Extras opens (it was left on
  the hidden button, so the arrow keys did nothing), and a button no longer
  comes back still lit after its list is closed.

- **The menu is three buttons with icons: 🎮 Play, 📖 Extras, ⚙ Settings.**
  Play and Extras each swap the row for a list of their own under the title
  (Play: Start Run, Continue, Custom Run; Extras: the manual, Collection, Run
  History, Tier List, Achievements, Customization), and Back or Esc returns.
  The three are spelled in 50px letters, the lists in 40px. The owner was
  asked how each list should be organised and kept all of it as built.

- **The menu is one row of four.** Start Run, Collection, Extras, Settings side
  by side under the title, each as wide as its word, with Continue beside Start
  Run while there is a save. Custom Run moved into Extras and the Collection
  out of it; the Extras list is the same row, wrapped. The title is back in the
  middle of the screen. A white sticker edge round every letter is built
  (`LetterOutline`) and off (`MainMenu.OUTLINE`) until the owner has seen it.

- **The menu's buttons are one column, a third larger.** Two to a row left
  each word about 200px and the logo letters did not read. The title moved to
  the upper part of the screen and the buttons stack under it (32px letters, 42
  on Start Run); the Extras list is seven rows the same way. Behind whichever
  list is showing there is a soft dark shade over the vortex, and the falling
  art is dimmed harder than its band (`MenuFallingArt.rect_dim`).

- **The menu's buttons are spelled in logo letters.** Every button on the main
  menu (the five under the title, Exit, the profile's name, the Extras list) is
  drawn the way the title is: a `TitleLetters` row from the same earned pool,
  rolled again every launch and whenever the pool changes. The buttons have no
  box: they stand under the portal, over the red, and each letter has a soft
  glow behind it in the portal's colour (`MainMenu.LetterGlow`), warmer and
  brighter on the hovered one. Plates in the portal's blue and buttons inside
  the portal were both tried first. Extras is no longer a pop-over; its list
  takes the main buttons' place, and Back or Esc returns. A label the pool
  cannot spell (a profile name with a character Rogue's font lacks) keeps its
  plain text.

- **The main menu is five buttons.** Start Run, Continue (when there is a
  save), Custom Run, Extras and Settings under the title; the profile, the radio
  and Exit in three corners. The manual, Collection, Run History, Tier List,
  Achievements and Customization moved into **Extras**, a second list that
  stays up behind whichever screen it opens (Back or Esc leaves it; Esc closes
  the Continue list too). The top-left corner's label,
  Switch button and three screen buttons are one button carrying the player's
  name, which opens the profile picker.

- **A Stats tab, with a completion meter.** The Achievements screen's last tab
  is everything the profile has done, in seven sections: Achievements, Games
  (different games beaten, perfected, won as the Amulet, beaten on Fracture 10,
  Amulets won on Fracture 10, each out of every game, with the totals beside
  them), Enemies, Characters (with a line per character), Collection
  Discovered, Unlocks Earned, and Run Records. A section's meter is the average
  of its lines and the overall meter the average of the sections, so a small
  section weighs as much as the thousand games. `GameStats` now keeps the
  highest Fracture each game has been beaten at and counts runs past the
  history's cap of 40. Numbers: `CompletionStats`; see `docs/achievements.md`.

- **Zoe counts different perfected games.** `perfect games` is how many
  DIFFERENT games have been perfected, not every perfect: one game perfected ten
  times is one. Her row reads "Perfect 10 different games."

- **Achievements come from the workbook, and Rodney is the third.** A new
  `achievements` sheet (`Tab | Unlocks | Description | Counted | Condition |
  Goal`) is written out by `tools/generate_achievement_tres.py` into
  `data/achievements/`, which is no longer hand-written; `check_data_sync`
  holds it to the sheet. Rodney is locked until a traditional roguelike has
  been beaten (`beat games traditional`, a new `games_beaten` count of
  different games, optionally of one type).

- **Achievements, and two locked characters.** A new screen off the main menu
  (★ Achievements, in the top row beside Customization) lists what there is to
  unlock, with a tab per kind of unlock: Characters is the only one so far.
  Manager is locked until a run holds 3 different coin-tagged items or loot at
  once; Zoe until 10 games have been perfected. The two are counted differently
  and each row says which: a single-run one shows a socket per step and "Best in
  one run: 2 of 3", with the best run's pieces in the sockets; a lifetime one
  shows a bar and "So far: 4 of 10". In the character picker a locked hero is a
  silhouette that can be looked at but not confirmed or rolled. Each achievement
  is an `AchievementData` in `data/achievements/`; the rules are
  `Achievements`, the progress `GameStats.achievements`. See
  `docs/achievements.md`.

- **One chest roller, and a Reroll on every chest.** There were two rollers:
  `RewardScreen` rolled the banked chests itself (Sacred Orb's re-draw, no boss
  pool) and `DropQueue` rolled every other (boss pool, no Sacred Orb). Every
  chest is rolled by `Data.roll_chest(rng, count, pool, from_boss)` now, so a
  rule about what a chest offers is written once — and `reroll_low_rarity`
  reaches every chest rather than the banked ones alone. A Reroll charge was
  spendable on the banked screen only; it works on the pop-up chest
  (`ItemDropModal.open(host, offer, reroll)`) and on the haul
  (`PostCombatScreen.reroll_chests`) too, by one rule: a charge re-rolls every
  rolled chest still open on the screen it is spent on, each the way it was
  rolled (`DropQueue.rolled_drop` carries `roll: {boss, pool}`, saved with the
  queue). A chest offering named items has no roll to repeat and no button.

- **A screen of chests says the gold it paid, once.** A banked chest pays gold
  as it opens, taken or skipped (`Data.chest_gold`). The total is one line over
  the chests ("+6 gold from 3 chests", `ItemDropModal.gold_text`): on the banked
  screen, and on the haul for the banked chests that land there
  (`PostCombatScreen.add_chest` takes what the page paid). The haul's line stays
  after the last chest is answered, because the gold did.

- **A chest shows its size.** The gift in every chest heading is larger and
  sits under an arc of stars, one per rung (Small 1 … Huge 4), over a glow in
  the colour of the rarity on the same rung (`ItemDropModal.chest_rank`,
  `_gift_badge`). The stars light one by one as the chest opens. A focused Take
  button is green like the others rather than the theme's orange ring, and a
  chest you take from leaves "✓ Took <name>" where it stood for a moment before
  closing up (`_flash_taken`), on the haul and on the banked screen alike.

- **Chests are drawn one way.** A chest used to look like three different
  things: the pop-up's cards (`ItemDropModal`), the banked-chest screen's own
  bracketed tiles under a green "Choose a Reward" (`RewardScreen`), and
  picture-only tiles on the haul. Every chest is an `ItemDropModal` now: the
  banked screen mounts one section per chest (`ItemDropModal.embed`) and adds
  only Reroll and Skip to the chest's own row of answers; the haul's compact
  card shows the name in its rarity's colour, the kind and two lines of what it
  does, with the rest on hover. Each wears the same heading, the gift (🎁) and
  its size in gold ("Large Chest — take 1 of 3", `ItemDropModal.chest_heading`,
  off `Data.CHEST_SIZE_NAMES`), the same gold frame, and the same opening: the
  gift lands and the cards are dealt, about half a second, finished by a click.
  The banked screen's backdrop was also 0x0 (`set_anchors_preset` without
  offsets), so the page behind it was neither dimmed nor blocked; it is both.

- **Title letters: Brotato.** B R O T A T O with their 3D sides, the O the
  potato with its headband drawn as the logo draws it (no side under the
  band, just its black edge: `extrude`'s new `colour_by`), and its two guns as
  a decoration pair at the ends of the title. The cutter's `as_drawn` gained `inside` and `skip_colours`
  (`docs/content-authoring.md`, "Title letters").

- **Title letters: Super Auto Pets smaller and closer.** Its letters are drawn
  0.9 times as big and pulled together until their white edges just meet, as
  in the logo; a negative `pad` now only ever counts between two letters of the
  same logo, so another logo's letter beside them keeps its gap.

- **Title letters: Ball x Pit bigger and roomier, Everything is Crab spaced
  by its outline.** Every Ball x Pit letter is drawn 1.12 times as big with
  0.06 of the line kept clear either side; Everything is Crab is spaced by
  what it draws (`space_by_ink`), so its outlined i no longer covers the
  letter beside it (`docs/content-authoring.md`, "Title letters").

- **Title letters: Super Auto Pets.** S u p e r A t o P t s, stood upright,
  each with the logo's black and white sticker edge (the cutter's new
  `outline.bands`), spaced by what each letter draws rather than its box, so
  a letter drawn wider gets more room and the edges never run into each other
  (`space_by_ink`, `ink_left` / `ink_right` in the index)
  (`docs/content-authoring.md`, "Title letters").

- **Title letters: FTL.** F T L, flat white, from the logo without its FASTER
  THAN LIGHT line (`docs/content-authoring.md`, "Title letters").

- **Title letters: Tangledeep.** T a n g l e d e p in sharp pixels, wood with
  its dark shading and outline, the T with its vines; the second e is a repeat
  and left out. The cutter's `pixel_outline` gained `around`, for an outline
  that rings a letter's 3D shading with its face where neighbours share it
  (`docs/content-authoring.md`, "Title letters").

- **Title letters: SNKRX.** S N K R X in sharp pixels, with the logo's solid
  dark-grey drop shadow turned into a real see-through shadow (the cutter's new
  `recolour`), each letter keeping exactly the shadow it casts. Also fixed in
  the cutter: `own_by_shadow` with `grow` 0 gave every shadow to the first
  letter (`docs/content-authoring.md`, "Title letters").

- **Title letters: Downwell.** D O W N E L, white blocks under the logo's red
  stripes; the second W and L are repeats and left out
  (`docs/content-authoring.md`, "Title letters").

- **Title letters: Slice & Dice.** S L I C E, D I C E in sharp pixels, sliced
  as the logo slices them, with dagger I's that run past the line; the die with
  the & in it is filed as `ampersand/`. Rebuilt pixel for pixel from Steam's
  logo (`docs/content-authoring.md`, "Title letters").

- **Title letters: Dungeon Clawler, stood upright off its arc.** D U N G E O N,
  C L A W L E R, with the claw (chain and all) as the C. The logo's two words
  curve, every letter leaning its own way, so the cutter gained `rotate`: each
  letter is turned upright for the title, and the game page's logo turns it
  back (`src_turn` in the index, `LogoProgress`) so it still fills in as drawn.
  The cutter also gained `outline.close`, which fills the navy plate into a
  letter's own notches (the A's legs, the W's V) instead of leaving see-through
  wedges, and lost a bug that left see-through pinholes round any smoothed face
  cut with `match_tolerance`. StarVaders had 13-42 in every letter; it is re-cut,
  and the pinholes are the only pixels that changed (`docs/content-authoring.md`,
  "Title letters").

- **Customization: costumes, icons and the title's letters** (`docs/customization.md`).
  A new main-menu screen with three tabs: each character's icon and full portrait
  chosen separately from their costumes; the pictures drawn in place of 🗝, ✸ and
  🏆 (the difficulty icon takes the trophy's place everywhere it is drawn, with
  the Fracture number on it, and Risk of Rain 2's changes image with the level);
  and which earned title letters the menu spells from, a game or a letter at a
  time, never leaving the title unspellable. Costumes and icons are a third kind
  of rank-up reward beside songs and letters, earned from their game or a
  character from it. The art the owner uploaded is the first set (20 costumes, 16
  icon sets), catalogued from the file names by `tools/build_cosmetics_index.py`;
  Isaac's and Ironclad's defaults are now their first games' art, with the
  sequels' art as costumes. The menu's falling art now drops only what the
  player has seen in a run, plus every look they have earned.

- **Collection: the character header, and a trophy you can read.** The header's
  portrait, name and game are bigger, and the character's line sits under them in
  quotation marks (the "About" card is gone). The rank is a gold bar with "Rank N"
  beside it and "X/250 xp" under it; what the next rank unlocks moved to the
  bar's hover. The Fractures card is gone: the 🏆 carries that record, and it is
  bigger everywhere it appears (characters and game covers), with the highest
  Fracture won written on the cup, and it sits centred on the top-right corner of the art (below the tier badge where a game has one). On the Progress page each goal beaten says the
  XP it gave ("+20 xp"); the ones not yet beaten don't. The Overview opens with the Level
  Up goal, then Base Stats with the Starting Loadout beside them, as pictures:
  each has its card on the hover and opens its own Collection page on a click
  (`_open_entry`, which every cell can be found by). The trophy is bigger on the
  grids (40% of the art's width).

- **Collection: Hide unseen, and Rank sorts.** Every tab's row has a *Hide
  unseen* switch (one for the whole Collection, kept across tabs; not offered
  under Unlock everything, where nothing is hidden). Games and Characters sort by
  **Rank** — most XP first. The loading tile now carries the background's bat.

- **Collection: nothing shown until it is seen; wider pages; a loading tile.**
  Every entry in every tab is a black silhouette named "???" until the player has
  seen it on screen in a run (`GameStats.seen`, a new per-profile record that
  starts empty — the owner chose not to backfill it from older records). What
  counts: a game offered or on the start picker, an enemy or boss on the board, an
  item shown or owned, loot in the pack, on the floor or offered (a pill, scroll,
  potion or wand only once identified), an event or machine met, a keeper behind
  the counter, a location entered, a character in the picker. A hidden cell opens
  a "???" panel, search won't find it by name, and the counter reads "· N seen".
  Settings → Unlock everything shows the lot. Every info popup is now 520px, the
  Games page's width (the character stats are four across). And the Games tab's
  scroll stutter: each cover was decoded on the main thread as it came into view;
  covers now load on a thread, with a `LoadingTile` (gray, the bat, a white swirl)
  in the frame until they land — event and location art too.

- **Collection: a Locations tab, and the character page in sub-pages.** Every
  location is listed, nothing hidden (a location is dealt, never found), sorted by
  tier, A-Z or game and searchable by tag. Its entry shows the art, the owner's
  description, what it does sorted into *when you arrive / while you are here /
  on its card*, its lean, and every enemy, boss, item, piece of loot and unit
  carrying a leaned tag (`Collection.location_favours`). The character entry "kinda
  jumbled together" (the owner): fourteen kinds of thing in one column at one gap.
  It is now a fixed header (portrait beside name, game and rank) over three
  sub-pages: **Overview** (about, stats as tiles, loadout as chips, level-up goal
  and reward), **Progress** (Fractures, goals beaten) and **Games** (beaten,
  levelled up at), each section in its own card. The page picked stays picked as
  ◀ ▶ steps through the roster. Also: search on the Shopkeepers tab now refilters
  (its debounced rebuild had no case for that tab).

- **Event gold up by half.** No new gold buttons (the owner's call): every gold
  number on the events that already use gold goes up about 1.5×, to follow the
  measured purse and the 4/6/9/13 shelf. Arcade Room 2 → 3; Jungle Maze +6 / +2
  → +9 / +3; Morphic Grove needs 9 (was 6); Ranwid and We Meet Again ask 6 for a
  relic (was 4); the Woman in Blue 3 / 6 / 9 for 1 / 2 / 3 potions (was 2 / 4 /
  6, needs 9); Whispering Hollow 6 for two pieces of loot (was 4). One one-shot,
  `tools/oneshots/_events_gold_times_one_and_a_half.py`; the event doc's §1.2
  table and worked examples follow.

- **Shop prices widen with rarity: 4 / 6 / 9 / 13.** The measured run (~47 gold
  answering every goal) could buy ~13 items at 3/5/7/9, nearly every one it was
  shown. The owner's answer: each rarity step a gold wider than the last (+2,
  +3, +4), so rarity costs more the rarer it gets. Loot stays two under (2 / 4 /
  7 / 11) and every character's starting Gold goes 3 → 4 so the opening purse
  still buys one Common (`tools/oneshots/_characters_start_gold_four.py`).
  Common had to move too — three shelf items in four are Common, so widening
  only the top (3/5/8/12) still bought ~13 — and at 4/6/9/13 a full-clear run
  buys ~10 items, a half-clear one ~6. `ShopSystem.ITEM_PRICES` is the ladder.
  A per-shop markup (each shop 25% dearer than the last) was built first and
  reverted the same day: the owner wanted rarity, not the run's progress, to
  set the price.

- **What a run earns, measured; Punch Off's game limit gone.**
  `tools/measure_run_gold.gd` plays whole runs headless through the real page
  (random start card, shortest road to the Amulet, a Dash or Scramble when the
  hand doesn't get closer, starting gear on) and counts every gold gained. A run
  that answers every goal earns about **47** gold (4.6 a game played), three in
  four about **36**, half about **27** — not the 8–15 the spec, the manual and
  two code comments quoted. Two bodies a game, a boss on every third spawn
  event, and runs that play more games than the panel card says (a 4-hop card
  ran a median 7) are why. Spec §14.1 carries the table and says the "two to
  four purchases" line no longer holds; the prices have not moved, that is the
  owner's call. **Punch Off** loses its `games >= 6` Requirement, which in 5–9
  game runs let it appear only in runs of seven games or more.

- **Event gold checked against the economy.** Every number in the sixteen
  events was priced against the shop (items 3/5/7/9, loot two under, never below
  2) and against each other. The owner's 24 Oct upload had already doubled the
  pool's gold to follow the 17 Oct ladder — Arcade Room, Woman in Blue, both
  Ranwids, Morphic Grove, Jungle Maze — and **Whispering Hollow** was the one it
  missed: 2 Gold still bought two pieces of loot, half the shop's floor and half
  the Woman in Blue's bottle. It is 4 now (`gold >=4`, and the button carries
  `needs gold 4` like the pool's other gold buttons). The rest already agree: 4
  Gold a random relic, 2 a piece of loot or a potion, about one Gold a point of
  Health wherever the two meet, 2 Max Health or a Key for a Small Chest.
  `docs/event-sheet-authoring.md` §1.2 is that table, and the worked examples
  that still quoted the pre-doubling prices (§14, §16, §17) say what the sheet
  says.

- **6 Nov follow-ups.** *Shields and pushes*: a body that lands on a packed
  board shoves its lane into you, and two of those pushes skipped the shields —
  picking a game stood its bodies up before handing over its Temporary Shields,
  and a report expired the leftover ones before the end-of-game bodies walked
  on. Shields now come first on a pick, and a game's leftovers expire after its
  end-of-game pushes (`docs/turn-order.md` §1 and §3). *Who gets pushed*: when the
  board has no room for the end-of-game bodies, hovering Completed Game or Lost a
  run outlines in red every body that press could push into you and puts a small
  "⚠ N enemies pushed into you" over the button (a lost run quotes its spawn
  chance); the body's info card says it will (or may, when lanes tie) be pushed
  into you and attack (`GameLoop2.push_targets`, planned
  for a one-cell newcomer; `pushes_due` counts the bodies with no room). *Key roads*
  only show while a Rift Key is held, and each offering card carries a small
  `🗝N` — how many places on its optimal route a key would open a road
  (`GameChoiceModal.key_roads`, shared with the popup's map).

- **5 Nov list (owner's ten).** *Curses*: the `curses` sheet has a `Tag`
  column; only a curse tagged `random` (Injury, Poor Sleep) is dealt at random —
  an event's `add_curse random` and the Hexer's spread both ask
  `CurseData2.is_random` (the Hexer used to deal Curse of the Bell). *Rift Keys
  kept dealing Abyss Odyssey*: the rift rotation sorts the least-used game first,
  so it led every keyed table; a game a key card has dealt is now not dealt at
  another table this run (`GameState.key_rift_dealt`, saved), and a redraw of the
  same table keeps its cards. *Key rifts on the route*: the game choice window's
  optimal path draws a dashed gold road (and a 🗝 on the game) wherever a key
  would deal a rift card, to the games two steps on it would lead to. *Cover →
  route*: clicking the cover beside "▶ Play X" opens the optimal path from it.
  *Event loot fits*: a table on an event that runs out of height shrinks the
  pack's cells (`LootGrid.max_fit`) instead of scrolling the 3x3. *Blood
  Donation*: the bag it pays comes up on the item modal (`GameState.offer_items`
  → `items_offered`) rather than vanishing into the inventory with the machine.
  *Ray*: the line draws itself out, holds and fades; its squares are no longer
  held lit afterwards. *Hits and shields*: a blow's shield breaks or its Health
  comes off when the number lands, and a blocked blow is thrown as a blue
  "◆ -N"; a crash's replay winds back the shield pool the hit really came out
  of. *Turn lag*: a crowded turn repainted the whole page once per
  `loop_changed` inside the turn (~40 ms each, before the first frame); the page
  now holds those while a turn resolves and repaints once — 278 ms → ~45 ms
  with 15 bodies. *Push*: the Push verb slides the body (and the crash jolt is a
  little longer) instead of repainting it in place. *Floor loot* can be dragged
  from one bare square of the board to another (`GameLoop2.move_drop`).

- **5 Nov fixes.** *Prepared / the bin crashed on a big piece*:
  `LootGrid._place` sorted a slot whose big piece had just been destroyed and
  asked for the first of zero cells; it now skips the stale slot until the
  rebuild. *A Scroll of Identify on the rewards screen showed nothing*: its
  pick went to the run page's pack, which the post-game screen covers; under
  that screen `begin_owned_pick` declines and the use modal asks in its own
  grid, as it already did under a drop modal. *The radio froze on open, ★ and
  ✕*: a star was in the list's rebuild key, so it rebuilt every row (10 s with
  all 3,112 songs unlocked); now only the rows whose playing/star/blacklist
  state moved are rebuilt (50 ms), and a rebuild shows the first 12 rows at
  once and adds the rest a few per frame (19 s → 0.4 s open). The playing
  song's cover stands left of its title. `Radio.has_file` remembers a lookup
  for 5 s, since every song question was a disk check per song. *The menu art
  starts at once*: it waited for the whole pool (~1 s) and dealt the opening
  pieces up to a screen above the top (~6 s to fall into view); now it deals
  as the pool bakes, capped at the share baked so the cover mix still holds,
  and the opening pieces enter a third of a screen above the edge.
  *Every stat change cost ~300 ms*: Radio and TitleUnlocks both redraw their
  unlocks on `GameStats.changed`, and `RankRewards.for_game` scanned all 3,112
  songs and every logo piece once per game. A refresh now runs inside
  `RankRewards.batch`, which counts both in one pass for that refresh only, and
  TitleUnlocks groups the pieces once rather than per game and per character:
  ~19 ms. A report fires that signal several times, so this was felt on
  reporting, on boot and wherever stats move.

- **5 Nov speed pass.** Boot ~2.95 s → ~2.3 s: enemy and boss art (22 MB of
  PNG) was decoded at boot because each `.tres` named its texture; it is now
  `image_path`, loaded on first read like the game covers, and the songs are
  one `data/songs.tres` (`SongLibrary`) instead of 3,112 files. Menu → run
  page ~1.8 s → ~0.7 s: the page is loaded on a worker thread while the menu
  is up. The run page's on-demand screens (map, Collection, shop, …; 1.7 s of
  compile between them) are compiled on worker threads once it is up, so a
  first open no longer pays it. Rogue's font is applied as a control enters
  the tree, with an end-of-frame check for code that sizes it later, rather
  than a frame late for every control — that laid every heading out twice.

- **4 Nov upload.** Sushiamo, Three Kingdoms: The Blood Moon, Tower of Babel:
  Survivors of Chaos and Worship, with their 7 connections; Abyss Odyssey,
  Clutchtime and Space Gladiators owned; the owner's `sports`, `hell` and
  `cats` tags; Milk Elemental (Vampire Survivors) and Dr. Mangler
  (Mewgenics). Both goals had been typed only into the owner sheets, so they
  were carried up into `goals` (`oneshots/_goals_milk_elemental_dr_mangler.py`,
  "it's creator" → "its creator").

- **Map Analysis follows the owner's layout.** The owner rearranged the
  dashboard in Excel: every table east of the measures moved (hubs you own
  under all hubs, the year table to R, buy table to W, map hubs to AC,
  influence to AG with α in AI2, edge spans under the degree table), and the
  influence chart now sits under the hub tables. `map_calc.py` wrote fixed
  cells, so a rerun would have written the old layout over it; table positions
  are now its `T_*` constants, and `--check` compares every formula it owns on
  the dashboard with them, so a table moved again fails the check before a
  rerun can clobber it. The influence chart is found by name: at its new place
  it would have counted as part of the chart block and pushed all eight charts
  down 14 rows.

- **Games to buy is two tables.** `Adds to the map` was a fifth column of the
  buy table, which ranks by owned games joined, so the games that add the most
  were scattered or missing. It is now its own top 20 under it (W27), ranked by
  map gain (a new `Map gain rank key` in Map Calc), with the map games each one
  would hang off.

- **Settings → Profile → Unlock everything.** A per-profile switch for a test
  profile: every Fracture level for every character, every radio song, every
  title letter and the Donation Machine's top shelf, while it is on. Asked at
  the four gates rather than written into the stores, so content added later is
  open too, and off gives back exactly what the profile earned; ranks stay
  real. The suite forces it off.

- **Verb chips only when you have them.** Bash, Dash, Transmute and Scramble
  are not drawn at 0 (an armed one stays), and Luck hides at exactly 0 but
  shows when negative. Keys still show at 0, by the owner's choice.

- **Luck be a Landlord's letters the right size.** Each was measured by its
  white face alone, so the one-pixel outline round it, a third of a six-pixel
  letter, sat outside its box: every letter came out a third too tall and
  overran its slot. A new config option, `box_whole`, measures a piece by
  everything it draws, outline included.

- **Rogue's letters smaller and further apart.** Drawn 0.86 of the line (was
  0.94; the lowercase k 0.79, was 0.86) and padded 0.09 either side (was
  0.03). Their black edge sits outside the box a letter is spaced by, 0.1 of
  the line, so it ate the whole gap and ran into the next letter; the pad now
  covers it.

- **Dungeon Crawl Stone Soup's letters.** D u n g e o n, C r a w l in red with
  their cream line and black ring (rings two letters share given to both), and
  S t o n e, S o u p in grey; repeats as `__2`, `__3`. The cauldron between
  DUNGEON and CRAWL is the dash, handles, feet and glow included.

- **BALL x PIT's letters.** B A L L P I T (the second L as `__2`), white with
  their cracks, each part a crack split off kept with its letter (a chip of the
  B, the P's lower-left, a chip in the I); and the orange X with its paint
  flecks, sized by the letters' rows so it overflows the line as in the logo.

- **Wizard of Legend's letters.** W I Z A R D, o f, L E G E N D (the second E
  and D as `__2`), white faces in their thin dark outline, each with its own
  element: the W's flames, the R's crystals, the first E's wind swirl, the
  second E's lightning (sparks and tip included) and the last D's plant.
  Those five are sized by their letter rows, so the effect rises above the line.
  The underline is left out.

- **Hand of Fate's letters.** H A N D, O F, F A T E (FATE's F and A as `__2`),
  carved gold cut solid at 2x, each with the soft shadow round it shared with
  its neighbours (`glow_share`) and its own sparkle: the D's top corner and
  FATE's F.

- **868-BACK's letters, cut and dropped.** Its pale glitch letters were hard
  to read on the title's band. `body` keeps the column bounds
  (`[y0, y1, x0, x1]`) added for them.

- **Returnal's letters.** R E T U R N A L (the second R as `__2`), each yellow
  face with the white smoke and yellow haze round it. The smoke runs from
  letter to letter, so each keeps the part nearest it and fades out into its
  neighbour's (`glow_share`, as Diablo's flames) instead of stopping on a seam.

- **Don't Starve's letters.** D o n ' t S t a r v e (the second t as `__2`, the
  apostrophe in `apostrophe/`), scratchy white strokes cut as drawn at 2x with
  their black edge and grey drop shadow. The letters run into each other
  through their outlines and shadows, so each is found by its white strokes and
  keeps what lies nearest them. The v's right stroke rises far above the
  line, so the v is sized by its body.

- **Luck be a Landlord's letters.** L u c k b e a n d o r and a lowercase l,
  pixel art rebuilt on the logo's grid (10.86px a pixel) and cut sharp at 12x.
  In the logo, letters next to each other share one black outline; each
  letter now gets its own complete one-pixel ring (`pixel_outline`). The
  second L, a and d repeat the first exactly and are left out. `pixel_grid`
  now treats a see-through block as background (this logo's transparent
  pixels are black RGB); Noita and Spelunky cut byte-identical. A title test
  that only asserted when a word repeated a game now always asserts.

- **The Royal Writ's letters.** t h e, R o y a l, W r i t (the lowercase r
  and the second t as `__2`), red brushwork cut as drawn with its black
  outline and cyan 3D side, the W's burn holes left see-through. Every
  letter stands apart in the logo, so nothing needed splitting.

- **The title is centred whatever opens it.** A piece's `pad` (room either
  side, given to Rogue's letters) now only goes between pieces: at the start
  of a row it pushed the whole row 1.26px right whenever Rogue's R opened the
  title, which CI caught one draw in about twenty-five.
- **Uma Musume's decoration:** the right half is smaller, and its bar lowered
  onto the line the runner trails (a `line_center` decoration now takes its
  `drop` too; it used to ignore it).

- **Noita's letters.** N o i t a, pixel art rebuilt on the logo's own pixel
  grid and cut sharp, the i with its dot; pixel for pixel the logo's own.

- **Diablo's letters.** D I A B L O, each in its own flame with its soft
  glow. Two new cutter options: `glow_share` fades a glow two letters share
  out into the neighbour's instead of cutting it on a seam, and `inpaint`
  rebuilds the ® as the glow it sits in.

- **Into the Breach's letters.** I N T O, T H E, B R E A C H, pixel art cut
  at 8x from the owner's sharper logo, each letter's haze and drop shadow
  drawn to the logo's own recipe, measured pixel by pixel (a new
  `synth_shadow` option): the dark-pink haze right outside the white outline
  is 14 alpha per unit of a 1-2-1 kernel over the body, the shadow the body
  moved 3px down-right. Laid back in place, the letters rebuild the logo.

- **Wildfrost's letters.** W I L D F R O S T, the O the gem, each with the
  logo's soft shadow drawn again under it.

- **Ember Knights' letters.** E M B E R with each letter's glow drawn again
  round its own shape (the logo's runs from letter to letter) and its flames
  hanging over the line, and K N I G H T S cut plain.

- **Dwarf Fortress's letters.** D W A R F and F O R T R E S S, the O the
  dwarf's head. Each DWARF letter's dark bottom band, cut short where the red
  row is drawn over it, is finished as a curve and a straight line at the
  height of its own clean columns.

- **Tiny Rogues dropped; Demonic Mahjong instead.** Tiny Rogues' letters,
  sword, staff, bow and logo are gone (the owner, after a long round of fixes
  to its perspective 3D sides). The cutter options built for it stay. Demonic
  Mahjong gives D E M O N I C, M A H J O N G, cut as drawn at 2x, and its red
  seal is the first decoration that stands alone on the RIGHT: `pick_decor`
  can now return `[{}, right]`, and a right piece with no left half is a unit
  of its own (`TitleLetters.unit_key`).

- **Tiny Rogues' letters, its sword i, and its staff and bow.** Cut from the
  main title alone (the "between Heaven & Hell" lines cropped off): t n y,
  R o g u e S with each face kept and its 3D side rebuilt, the sword as the i,
  and the staff and bow as a decoration pair. `extrude` learned to shade by
  direction (`colour_down`: maroon walls, navy floors) and to ring a letter in
  its own outline (`outline`), and fill learned `rgb_ranges` and
  `exclude_rgb_ranges`, since the sword, staff and bow touch the letters and
  can only be told apart by colour.

- **The game card and the Collection page put the logo beside the cover, and
  the Collection counts a game's songs.** The year, type and connections now
  stand under the cover, and the logo takes the room beside it as large as it
  fits (`LogoProgress` fits itself to whatever it is given). On the map card
  the rest of the facts (shop, shields, pace, rift) run under the pair at
  full width, or stand beside the cover when there is no logo. On the
  Collection page the name is the heading above a game with a logo; a game
  without one keeps the same shape with its name large beside the cover.
  Beside the record, "♪ 12 / 71" counts the game's songs on Roguelike Radio
  (hidden when it has none), and opens the radio filtered to that game, with
  a chip to clear it.

- **A game's logo fills in on its page as its letters are earned.** Every game
  with letters cut from its logo shows the logo under its cover on the run
  map's game card and the Collection's game page: greyed until earned, each
  earned piece laid on in the very picture the title draws, at the place it
  was cut from, and the original in full colour once complete, with "5 / 14"
  under it. A piece earned since a game's page last showed it glows once
  (`TitleUnlocks` now keeps `seen` beside its draws). `LogoProgress`;
  `tools/logo_letters.py` now writes each logo to `title/logos/` and each
  piece's `src`. The grey was first just dimmed, which left Darkest Dungeon's
  black ink black, so its earned letters looked locked; it is now a see-through
  mid grey.

- **Vampire Survivors' letters, all sixteen, and the crab's legs move to the
  subtitle.** Only the gold faces are cut from the logo; the 3D side is
  rebuilt per letter by sweeping the face (`extrude`), which can now shade
  from one colour to another and fade out (`colour_far`, `alpha`,
  `alpha_far`, `soft_edge`), matched to the logo's see-through grey-brown
  side. Rebuilding the side is what let the joined faces (AMP, RE, UR, VIV)
  come apart with plain vertical splits: a first cut kept each letter's side
  as drawn and so could only take the six that touched nothing. Decorations
  now belong to a row: `subtitle` in a config marks the crab's legs as the
  subtitle's, which flips its own coin for a pair; the title draws the rest.

- **The owner's notes on the title.** The menu's title is now "Roguelike-Like"
  (a capital L, so the second word gets a capital-height letter too). The
  crab's h sat too high and too big: its hand-set `body` rows started 47
  source pixels below the h's real top, so it was blown up to fill the line
  and poked out above. Two new per-piece settings, `size` and `pad`, carry the
  owner's eye into the index: Dead Cells' thin letters are drawn 1.12 times as
  big, on the baseline, and Dead Cells' flame keeps 0.08 of the line clear on
  each side. Then, on a second look: the k the owner meant was Rogue's, not
  Darkest Dungeon's (put back). Rogue's letters are all drawn 0.94 with 0.03 of
  the line either side, its lowercase k 0.86 (`tools/rogue_letters.py`'s
  `SIZE`, `PAD`, `SIZE_OF`), and Balatro's A is 1.05 and moved down 0.05 of the
  line by a third setting, `drop`. Then every Balatro letter got the A's 1.05;
  a capital place now prefers a capital-shaped letter (Darkest Dungeon's r as
  the title's R read as a T); a decoration is lifted rather than hung into the
  subtitle (Darkest Dungeon's torch covered its first letters); and the
  subtitle's letters are spaced 0.16 of its line apart instead of 0.06
  (`MainMenu.SUBTITLE_GAP`), since at 30px they ran together. The subtitle is
  now 36px tall (`MainMenu.SUBTITLE_HEIGHT`, was 30).

- **Title letters are sized by case.** Every logo letter used to be drawn the
  whole line's height, so Darkest Dungeon's small a stood as tall as a
  capital. Now the text's case decides (the owner's choice over keeping each
  logo's own proportions, which made Slay the Spire's e a quarter height and
  Hades' H D E S half height beside its big A). A capital place is the whole
  line. A lowercase place draws a capital as a small cap at Rogue's x-height
  (0.7) on the baseline, and a letter cut as a lowercase shape (`lowercase` in
  four configs, `form` in the index) as lowercase, with ascenders full height
  and g j p q y hanging 0.3 below. Rogue's letters already worked this way and
  are unchanged. `TitleLetters._size`, tests in `test_title_letters.gd`, whose
  layout test now unlocks every logo letter (it had only been laying out
  Rogue's).

- **Darkest Dungeon's letters, and its torch as the first one-sided
  decoration.** D a r k e s t, D u n g e o n are cut from the logo like
  Mewgenics' black ink (`tools/logo_letters/darkest_dungeon.json`). The joined
  `ar` and `ung` are parted with vertical `splits`, and the a's foot is moved
  back off the r with `assign`. The torch (`darkest_dungeon_torch.json`) is a
  `decor_left/` with no right half, so `TitleLetters.pick_decor` now returns a
  left decoration alone when it has no partner, and the title puts it on the
  left only. It is sized by its ring (`body` rows), so the flame and handle
  overflow the line the way the logo draws it, at about twice letter height.
- **Headings and buttons are set in Rogue's font.** The same IBM PC font the
  title starts in (`fonts/Px437_IBM_VGA_8x16.ttf`) is now on every Label at a
  heading's size (FONT_SUB and up) and every Button labelled at FONT_BODY or more.
  It is a bitmap font drawn for 16px, so sizes snap to 16 (32 for verdict-sized
  text) with antialiasing off. Body text, chips, and buttons that wrap or run
  to two lines (the checklist's goals, the lost-run tracker) keep the ordinary
  font. One rule in `UITheme` ("Rogue's font"), applied to each Label and Button
  as it enters the tree (wired by `Settings`), rather than a hundred call sites;
  tests `test_rogue_font.gd`. The owner looked at the whole UI in it first and
  chose this: below 16px the font falls apart.
- **The title starts in Rogue's own font; the logo letters are earned.** Every
  printable character of the IBM PC font Rogue was played in (VileR's Px437 IBM
  VGA 8x16, CC BY-SA 4.0, in `fonts/`) is rendered by
  `tools/rogue_letters.py` into the title-letter folders as `<piece>/rogue.png`
  (and `rogue__lower.png`), sharp pixels with a black edge, boxed by the font's
  cap band so lower case and punctuation keep their size. Those are everyone's
  from the start. A letter cut from a logo now has to be EARNED: a game or
  character rank pays a radio song or a title letter, 50/50 (`RankRewards`, a coin
  worked out from the owner and the rank, never stored; a side with nothing left
  pays the other, so a game with no logo cut still earns a song every rank). A
  game draws from its own logo, a character from any; the new `TitleUnlocks`
  autoload keeps the draws per profile (`title_letters.json`) and toasts each one.
  Punctuation has named folders now (`TitleLetters.PUNCT`).
- **A death outside a game report waits to be seen.** A potion, a pill, an event's
  bill or a curse used to raise the end screen on the frame Health hit 0, over
  whatever did it. A piece used from the pack now shows its outcome with the
  death on it and a Continue button; anything else puts up the death card
  (`DeathCard.gd`: Health 0 and the log's last lines). The end screen opens on
  Continue (`Overworld2._hold_death`). Deaths in a report are unchanged: they
  already wait for the playback.
- **The menu's art comes into the portal whole and fades as it goes in**, rather
  than starting faint and brightening (`MenuFallingArt.SINK_ALPHA`).
- **The game is red now, to match the main menu's vortex, over drifting bats.**
  The owner's bat pattern is back (`shaders/menu_bats.gdshader`, served by
  `UITheme.bat_backdrop()`), drifting down and to the left at 18 x 12 px/s,
  behind the Collection and the run page. `UITheme`'s five surfaces (`BG_DEEP`,
  `BG`, `PANEL`, `PANEL_HI`, `BORDER`) and the pattern's two colours come from
  one entry of `UITheme.PALETTES`; the owner tried grey and five reds over every
  screen and picked `rift`, the deep red closest to the vortex. Everything drawn
  from the theme (buttons, dropdowns, the run's Menu, Settings, every panel)
  follows it; the menu itself keeps the vortex. The dim text colours lost their
  brown. The Collection's panel is see-through so the bats show behind its grid.
  Every surface that used to be typed in by hand (~45 across 20 files: pips,
  pills, wells, panels, the Tier List's Unranked chip, the tooltips) now reads
  the palette, including a sixth surface, `WELL`, for the darkest recesses; the
  green go button is `UITheme.GO_*`, and the gold and red notice boxes mix
  their accent into `BG_DEEP`. `test_design_tokens` fails on a new dark surface
  literal outside `UITheme`, with three deliberate exceptions listed by reason.

- **The main menu's title is spelled in cut logo letters, over drifting bats.**
  "Roguelike-like" and "The Search for the Amulet of Nivlac" are now built from
  the ~200 letters cut out of 17 roguelikes' logos, a different mix every launch
  (`TitleLetters.gd`; a word avoids reusing a game while another is left). Every
  letter is sized by its own letter height and centred, across and down, by its
  own letter box from `index.json`, so a glow, a shadow or an attached knife
  never shifts it; what hangs off a letter overflows rather than growing the
  row, and the row asks for no width, so the buttons stay 400px. Half the
  launches put a matching pair of decorations at either end: the crab's claws,
  its legs, or Uma Musume's runner and her speed dash (cut apart into a left and
  a right piece). The scene's two Labels stay as the editor preview and the
  fallback. Behind it, `shaders/menu_bats.gdshader` repeats one bat on the
  owner's pattern's lattice in two dark greys, drifting from top right to bottom
  left. `test_screens_fit` lets a title letter's overhang run past the canvas
  (the letters' own line is still measured).

- **28 Oct evening upload: 4 new games, 16 connections; a better "Game to
  buy" table; docs caught up.** Lucky Hunter, Poker Quest, Tokoyo: The Tower
  of Perpetuity and Wretch: Divine Ascent are on the chart with their proof
  screenshots, and Dicealot and House of Necrosis are owned. The owner's new
  wording for Whip and Bloody Tear ("Defeat a vampire with a melee weapon",
  typed into `weapons`) is carried up into `goals`
  (`tools/oneshots/_goals_vampire_melee_wording.py`). `Map Analysis`'s **Game to
  buy** table gains **Connects to** (the owned games it links to, by name) and
  **Adds to the map** (how many games a run's map gains if you buy it: itself
  and any owned off-map games it pulls on, checked against the real graph for
  all 20 rows); the hub and influence tables moved two columns right to make
  room, α with them (now AP2). The README still listed the four node kinds
  §19.10 retired; it, the architecture doc, the overlay's CSS and a dozen code
  and test comments now say what a run does today. The research docs stopped
  asking for done work: `docs/new-roguelikes.md` drops the 24 games now on the
  sheet and works its Map effect out again from today's map, `proof-missing.md`
  has the current proof count, and a location-effect idea that a sheet
  location already does in full (Free Passage is The Void, Devil's Deal and
  Glass Floor are Dark Room, Scorched Floor is Burning Basement, Cobwebs is Caves) is marked
  `on sheet` by `research.py build` from now on.

- **27 Oct upload: 13 new games, 26 connections, and an Influence score on
  `Map Analysis`.** Berserk Mode, Blood Vial, Force Reboot and Mullet Madjack
  (all from Post Void, which stops being an owned dead end), Tribes of Midgard,
  Dungeon Souls, Overture, Battlestar Galactica: Scattered Hopes, Sentry, Snake
  Farm, Hunter's Moon, Descenders and Descenders Next are on the chart, with
  proof screenshots. Their research found one new pair (Don't Starve → Tribes
  of Midgard, in Norsfell's own words), three developer leads, Hel, a Raven
  character and a Blood Vial relic. Two wikis matched the wrong work (a
  Minecraft series for Overture, the TV show for Battlestar) and are set to
  none by hand. **Influence** is Katz centrality: every game a game influenced
  counts 1, the next generation ½, the one after ¼, over every path. It is
  live formulas in `Map Calc` (16 generation columns, because influence runs
  13 games deep and five generations would have cut Hack from 291 to 200),
  with the decay α in `Map Analysis`!AN2 and the top 20 at AL:AR. Spelunky
  Classic leads (647), then NetHack, The Binding of Isaac and Slay the Spire,
  which has the most direct influences (163) and is fourth. A stacked bar under
  the table splits each score by generation (one blue, dark = direct), so a
  game living on its descendants (Hack, NetHack) reads apart from one living on
  its own reach (Slay the Spire, Vampire Survivors).

- **A clean-up: the old build's leftovers are gone, and the docs say what is
  true.** The pre-2.0 items, characters and curses (`data/items/`,
  `data/characters/`, `data/curses/`, their art in `images/`), the old HTML
  build (`legacy-web/`) and a catalogue nothing read are deleted; the owner keeps
  a copy. The item grammar that eight generators share is `tools/item_dsl.py`
  now. The 87 scripts that each edited the workbook once moved into
  `tools/oneshots/`, and still run from there. Five finished plans moved to
  `docs/archive/`, and the live docs, a few code comments and two tooltips that
  still talked about Shop and Champion nodes were brought up to date with the
  shop bar. Monstrum shows its PNG cover.

- **25 Oct upload: 6 new games, 3 proven connections.** Abyss Odyssey, Frost,
  Neon Chrome, Out There, Paranautical Activity and Teleglitch are on the chart.
  Paranautical Activity (from Spelunky Classic and The Binding of Isaac) and
  Teleglitch (from Spelunky Classic) arrive with proof screenshots; the other
  four have no connections yet, so they sit off the map. Their research found
  developer leads for five of them and eleven candidates (Dobee, Poseidon, Canned
  Meat, the Nailgun, Paganini's bargain, Ekeko's shop and more).

- **The node kinds are gone; shops come off a shop bar (§19.10).** The owner
  found the kinds complicated things without making for interesting pathing —
  the final route is rarely on screen when the choice is made — and made shops
  hard to find. Every game now stands two bodies and the Amulet its boss; no
  event fires on arrival. A 🛒 bar beside the gold fills by one per enemy
  defeated (bombs don't count). Full, it opens a shop at the game you are
  standing at, before or after playing it, and the shop stays there for the run:
  one per game, marked 🛒 on its card, the route, the map and the stream
  overlay. The first shop costs 4 kills, each after it one more. Saves from
  before this are not resumed (`SAVE_VERSION` 4).

- **A rift that needs a key wears one.** A 🗝 sits on the bottom edge of the
  cover of a Rift Key card, on the offering and in its popup, so it reads apart
  from a rift that is already on the map and from a free rift.

- **24 Oct upload: 8 new games, connections, radio fixes.** Islantiles,
  Goaldeck, Internet Survivor Survivors, The Gate Must Stand, Nitro Kid, Super
  Alloy Crush, Lootbound and Inventorix are on the chart; 121 radio songs now
  carry their artist and album, so their ids gained the artist.

- **24 Oct upload: one use at a time, weapon batteries, a Shopkeepers tab.**
  Using an item or a piece of loot while another use is still waiting for its
  target puts the waiting one back unspent (an armed relic, a throw, zap or
  swing, Push, Bomb, the Smelter's popup); a pick a spent scroll is waiting on
  is finished first instead. A weapon in the pack wears the item battery in
  place of its Swing button until it is full. The Collection's tabs share the
  title's row and, with the Loot sub-tabs, are compact; Shopkeepers is a new
  tab. The main menu fits with saves on it (Continue was pushing the column off
  the bottom of the 720 canvas, which a 1440p screen draws at 2x), and its save
  list scrolls. Jungle Maze Adventure pays double gold. 834 songs from 25 new
  albums are on the radio, with the owner's radio-sheet fixes.

- **The board's strip is DIFFICULTY now, in two lines.** "AMULET PRESSURE"
  over a row of six equal-weight labels became: the tier with its four pips and
  the location on the first line; the spawns to the next boss, the Amulet's
  distance with its pressure pips, and what ending this game costs on the
  second. The panel keeps the pressure band's colour, the boss warning still
  takes the second line while it is up, and the strip is a line shorter.

- **A location's "when entered" waits for the next game picked, once.** The
  run's first location arrives with its first game instead of onto an empty
  board, and one dealt mid-game or at a game's end waits for the next pick
  (`GameLoop2.location_arrival_due`). An Event or Shop node enters it too; a
  Scramble does not. Its popup says so while it waits.

- **A body blocked by a poop hits it for what it would hit you for** —
  Strength, Burn, Fractures and rifts included — rather than for 1.

- **Locations: the floor the run is standing on.** The run is dealt a Low
  location at its start and a new one of the new tier at every difficulty up.
  Nobody chooses it, and it has no goal (the owner, 23 Oct): it arrives with a
  popup of its art and what it does, then sits beside "Low difficulty" on the
  board's strip — hover for the card, click to reopen the popup. A location
  does things on arrival (Burning Basement lights fire and stands a fire body,
  Dross lays poops, The Hive stands bugs), changes a rule while you are there
  (Dark Room and The Chest double the damage you take, The Void puts a free
  rift in every offering), and can offer a trade a few times (Dark Room: 2 Max
  Health for a devilish chest; The Chest: a Key for a chest). Its `Tag Type` /
  `Tag % Up` lean every roll a tag means something to — enemies, bosses,
  relics, loot, shop shelves — by weighting tagged things up inside the bucket
  the roll already chose, and with no lean the draws are exactly what they were.
  An `arrive:` clause or an action's payout can be anything an item's Effect can
  say, so a location can already do most of what an item can. The **poops** are
  the first units that BLOCK: a body that walks into one hits it instead, the
  player can bomb it, and it pays whoever breaks it (loot or a fly, gold, or
  Health). `docs/locations-design.md`; `tools/generate_location_tres.py`;
  `test_locations.gd`.

- **Location research has no goals any more, and there is a pool of effects to
  match.** The 45 location candidates in `research/locations.csv` lost their
  goal columns and say what they do instead, with an Effect wherever the
  location grammar can already write it (38 of them). `research/location_effects.csv`
  is 106 effects built from the game's own content — tiles, units, statuses,
  curses, verbs, shops, machines and rules — each with what it reuses, what
  kind of place it suits and, for the 54 not writable yet, the one piece of code
  it waits for. Both are sheets of `tools/Research.xlsx`.

- **`map_calc.py` keeps the styles Excel gave its cells.** It wrote fixed style
  numbers over the dashboard, and the 23 Oct upload had been re-saved by Excel
  with three fewer styles, so a rerun pointed cells past the end of the list and
  openpyxl — every generator — refused to open the workbook at all.

- **Ripple Basin's shield now lands before the swing it is for.** A lost run
  fired its `run_lost` hook after the enemies' turn, so the Temporary Shield
  only ever covered the next lost run's hit, while the comment above the emit
  said it came first. The owner ruled for the comment: `GameLoop2.log_attempt`
  now fires `run_lost` and then runs the turn. The Ripple Basin tests had stood
  their body at the back where nothing swings, so they passed either way;
  `test_the_shield_stops_the_swing_the_lost_run_buys` stands one in reach.
  `docs/turn-order.md` §3 and its order block moved with it.

- **`docs/turn-order.md`: what fires first, and a check that keeps it true.**
  One game in the order the code runs it: picking a game, everything you can
  press while playing, a lost run's turn (ground, then one action per body,
  then the step, then stuns wearing off), every step of the report, the
  screens after, and the two chains everything calls into (a kill, a hit on
  you). §0 is the order a single trigger walks your items in. Each section ends
  in an ` ```order ` block — a function and the source snippets that must
  appear in it in that order — and `tools/check_turn_order.py`, now in CI's
  Content pipeline, fails when one is missing or has moved up. Tracing it found
  one disagreement, `run_lost` firing after the swing its comment said it came
  before, fixed in the entry above.

- **The owner's 22 Oct upload: 26 games, 18 connections, a proof clip, and
  their research.** Bloodletter, Bravery and Greed, Chained Beasts,
  Cursemark, Enter the Chronosphere, Grail, Hell Deck, I.Rule, Infinity
  Sweeper, Kinny and the Cosmic Cauldron, Metal Bringer, Necropolis,
  Nullpoint Protocol, RentPoly, Rogue Monster Rush, Rogue Waters, RogueDiceR,
  Roundguard, Samurai Bringer, Spell Disk, Tales & Tactics, The Land Beneath
  Us, Thysiastery, Touhou Hero of Ice Fairy, Transcendence and Uncle Chop's
  Rocket Shop are on the sheet, all with covers. Gecko Gi is Backpack Hero's.
  The Kinny clip is an `.ogv`, and `teamfight-tactics---tales_tactics.png` is
  renamed with underscores (a hyphen inside an id splits it into two games).
  **Research, every kind:** 9 connection rows (Hades → Nullpoint Protocol, to
  review; leads for the studios' other roguelikes, among them Arcane Eats,
  whose announcement names Slay the Spire and Monster Train; and one
  `nothing found` row covering the rest). The content kinds got 26 rows:
  Thysiastery's Mirror and Bloodthirsty Shrine events, Pain Reversal and Rot,
  Accursed Coin and Tear of the Dead; Grail's Rabid Rat, Ratagnan and three
  cheese cards; Necropolis' Raven's Wing, two Codexes and the Brazen Head's
  task; Spell Disk's Bear set; Infinity Sweeper's Gold Mine and Goggles;
  Alidanna, Cirno, I.Rule's Curse of Vanishing, and Chained Beasts' Broken Leg
  and Paranoia. Seven more ideas went into the Clones of rows they repeat
  (Screamer, Yamata-no-Orochi, Kinny, Captain Cutter, Suria, Adventurer's
  Backpack, Avenger's Tome). Every game is marked for every kind. Two wiki
  matches are wrong (Transcendence's is another work, Bloodletter's is Tomb of
  the Bloodletter's), and the ledger says so. Reddit refused the container,
  so that pass found nothing. Left for the owner: Enter the Chronosphere's
  tweet shows "three of the inspirations" in an image, and the sheet has two;
  RPGamer's Thysiastery interview refused the container. The sheet's four
  backward-in-time edges (HyperRogue ×2, Red Rogue, Wayward) predate this
  upload and are untouched.

- **Four duplicate rows are gone from `connections`.** Balatro → Driving
  Rogue, Balatro → Insider Trading, Baroque → Kernel Hearts and Balatro →
  Lexispell came in on 18 Sep (`d532ab3e`) and again, every cell the same, in
  the 23 Sep upload (`5d73bbf9`), and they sat on the sheet for a month. The game
  never counted them twice, because the importer and `RunGraph` skip a repeated
  pair, but the sheet's Connections count, Average degree and the four games'
  Degree did. `tools/_connections_duplicates_setup.py` deletes them in the
  sheet's XML, so the styles and the 1006 Source hyperlinks stay with their rows.
  It refuses to run unless each deleted row is identical to the one above it.
  1556 rows → 1552, the same 1552 connections the game already had; `data/`
  is unchanged.

- **`Map Analysis` can't be broken by editing rows any more, and it measures
  the map a run actually walks.** The owner's 22 Oct upload had the dashboard
  at `#REF!`: Median degree, Largest hub, Average degree (owned), both hub
  tables. `Map Calc` read the other sheets row by row (`games!$A933`). When a
  row is deleted, Excel turns that reference into `games!#REF!` and moves every
  reference below it to the row above. A single `#REF!` in the degree column
  fails every MEDIAN, MAX and LARGE over it. That is the third time
  (see the 12 Oct entry and the realign below). The cause is fixed this time,
  not just the rows: `tools/map_calc.py` writes every per-row read as
  `INDEX(games!$A:$A,ROW())`, a whole-column reference Excel never rewrites. It
  mirrors the connection names into `Map Calc` so that no COUNTIFS pairs ranges
  from two sheets (a deleted row there is a `#VALUE!`). Deleting a game,
  inserting a blank row and deleting a connection in LibreOffice now leaves
  every figure right and no `#REF!` anywhere. `map_calc.py --check` runs in CI.
  It fails on any `#REF!`, on a `Map Calc` formula that isn't what the script
  writes, and on a block or the year table running out of room; a rerun lays
  them down larger.
  **New: an "On the map" section** under the measures, for the owned games in
  `RunGraph`'s main group (the games a default run's routes reach): 533 games,
  915 roads, **average degree on the map 3.43** (only roads to other map
  games), median 2, largest hub 102 (Slay the Spire), 228 dead ends (43%), 61
  owned games off the map, 51 of them in the rift pool, and 23% of connections
  crossing genres. "Average degree (owned)" (4.09) still counts links to games
  you don't own; the new figure doesn't. The degree table has an "On the map"
  column, and there are two new tables: the biggest hubs on the map, and
  **Game to buy**, which ranks unowned games by how many owned games each
  would join (PengPong and DoomRL, 7 each). A spreadsheet can't find connected
  components, so "on the map" means owned, with an owned neighbour, and not
  half of a two-game island. That is exact while every island is a pair (all
  five are). `--check` computes the real component and names any bigger
  island. All of it matches `dump_map_health.gd` (533 on, 61 off), and an
  independent Python count matches every figure. The charts moved down 13 rows
  to make room, keeping the owner's two-column layout.

- **The X searches in each new game's brief include "inspiration".** Search
  engines don't stem tweets, so `"<game>" inspired` missed the tweet that gave
  Enter the Chronosphere its Hades and NetHack (the owner found it with
  "inspiration"). `new_games.md` now links `site:x.com "<game>" inspiration` and
  `site:x.com "<game>" inspired` for every game (`x_searches()` in
  `influence_research.py`).

- **The Collection no longer crashes on a sort button, and Loot draws like
  Items** (the owner, 21 Oct 2026). Every sort button, sub-tab and type filter
  rebuilds the tab it sits in from inside its own signal, and the rebuild
  `free()`d that button mid-emit ("freed or unreferenced while a signal is being
  emitted from it"). `_clear_children` now detaches and `queue_free`s.
  All nine Loot sub-tabs are a grid of pictures with a popup, the Items tab's
  shape, and a piece with no art of its own (every pill and wand, six potions)
  loops through the run's capsules, sticks or vials at random rather than
  wearing one stand-in.

- **Camp is made on the way out** (the owner, 20 Oct 2026). It left the ☰ Menu:
  Exit and Main menu offer **Make camp first** when one is owed, and taking a
  card saves and returns to the main menu. The deal is kept until a card is
  taken (`GameState.camp_deal`, saved), so backing out and reopening can't
  reroll it. Study and Tinker spend the camp when their pick is answered, and
  their pick has a **Back** to the run (`OwnedPick.on_cancel`). A game in play no
  longer shuts the camp: a win this session earns all of it. Draft opens its own
  loot screen so the camp leaves only once the card is answered.

- **The camp shows the journey and the session** (the owner, 20 Oct 2026).
  Above the two cards: the whole road walked, cover to cover with arrows, this
  session's stops lit and the earlier ones faded; under it the session in
  numbers — games played and beaten, goals, enemies, lost runs, Health, time. A
  session runs camp to camp (`GameState.session_mark`, saved; `Camp.session_stats`
  reads "now minus the mark" off records the run already keeps). The road stays
  two rows at 720p, shrinking and then folding its oldest stops. Also fixed: a
  save whose per-stop outcomes did not line up with its road assigned an untyped
  `[]` to `path_beaten` and stopped loading halfway.

- **Camp: the end of a session is a decision** (the owner's design, 20 Oct 2026;
  [`docs/rest-site-design.md`](docs/rest-site-design.md)). ☰ Menu → ▲ Make camp,
  between games, once a game has been beaten since the last camp. Two cards, take
  one: **Rest** (+2 Health) always, and one dealt from a random game beaten since
  the last camp by its type — Traditional identifies a piece of loot, Deckbuilder
  a random card, Strategy 2 charges into something, Action +1 Shield that stays.
  A card that could do nothing is never dealt. Making camp saves the run; Exit
  offers it when one is owed. `scripts/runtime/Camp.gd`, `CampScreen.gd`,
  `GameState.games_beaten_since_camp` (saved), `test_camp.gd`; the manual's
  *Playing the game* teaches it, so `docs/rules.md` does too.

- **The README is split, and the rules are a page** (the owner, 20 Oct 2026).
  The README was 161 KB and its pointer in CLAUDE.md still said ~20 KB. It is a
  short front door now — the pitch, a run in brief, what is in the build, getting
  started, the layout, a map of every doc, the roadmap — and its sections moved
  whole to [`docs/architecture.md`](docs/architecture.md) (autoloads, screens,
  window, data, Luck, conventions), [`docs/streaming.md`](docs/streaming.md) (the
  overlay) and [`docs/content-authoring.md`](docs/content-authoring.md) (art,
  generators, events, objects), corrected where they had gone stale: the escort,
  the 5–7 start band, the deleted D20 `EventModal`, Run History "still a stub",
  the old content counts, gaps "only on the nine run screens". New:
  [`docs/rules.md`](docs/rules.md), the in-game manual rendered as a page by
  `HowToPlayMarkdown.gd` and held to it by `test_rules_doc.gd`, and
  [`docs/rest-site-design.md`](docs/rest-site-design.md), the end-of-session Camp,
  designed and waiting on the owner.

- **Escape opens after ONE lost run at a Traditional game** (the owner, 20 Oct
  2026). Three everywhere else. A lost run of NetHack or Caves of Qud can be an
  evening, so three of them put the door days away; a lost Spelunky run is
  minutes, so the others keep three. `GameLoop2.escape_after_lost_runs(game)`
  is the one question the button, its hint, its hover and the manual ask
  ([`docs/games-first-redesign.md`](docs/games-first-redesign.md) §3.2).

- **Alchemize identifies its potion, The Necronomicon, Gecko Gi** (the owner's
  upload, 19 Oct 2026). Alchemize now reads "Gain +1 Random Potion and Identify
  it": a card's `gain_loot` takes `identify`, which rolls the piece, identifies
  it and then offers it, so the offer shows a potion the player can read
  ([`docs/cards-design.md`](docs/cards-design.md) §5.9). The Necronomicon
  (Isaac, Uncommon, Charged 3, `devil_room`) stuns every body on the board.
  Gecko Gi (Backpack Battles, Rare, 2x2) brings `harmless_status burn`: Burn's
  missed bill deals no damage while it is held, and the checklist row says so
  ([`docs/loot-passives.md`](docs/loot-passives.md) §17). Worlds Upon The Wind
  owned.

- **Fifteen Slay the Spire cards, and destroying loot is binning it** (the owner's
  upload, 18 Oct 2026; [`docs/cards-design.md`](docs/cards-design.md) §5.9).
  After Image, Alchemize, Bloodletting, Bullseye, Cleave, Exhume, Fiend Fire,
  Finisher, Offering, Pommel Strike, Prepared, Reaper, Second Wind, Shrug it Off
  and Stack. New card verbs: Stun or a status on the body a card is aimed at, on a
  lane (Cleave) or on the board (Reaper); `per=` counts (pieces destroyed, bodies
  hit, other cards used this game); Health as a price (it can end the run);
  destroying the other pieces in the card's pack row; and three pickers (destroy
  2, charge one thing to its top, exhume any destroyed piece). Every effect that
  destroys loot now goes through `GameState.destroy_loot_at`, so it lands on the
  run's destroyed pile and a destroyed card pays Trading Card ("when destroying a
  card"). `card_used:` is a relic-grammar hook. The same upload: the `characters`
  sheet's Radio column is folded into Game, which can name several games
  (Isaac's); the Isaac and Backpack Battles keepers are renamed
  `Shopkeeper (Isaac)` / `Shopkeeper Furcifer` (old ids still load); Shattered
  Pixel Dungeon and SULFUR owned; Rift Wizard → Roguefort connected.

- **The first four shopkeepers** (the owner's design, 17 Oct 2026; spec §14.6).
  Charon (steal 3 gold and fight him; beaten, shops are -20% for the run), Jimbo
  (jokers and card packs), Isaac's Shopkeeper (a shelf that grows with the
  Donation Machine's best bank across runs; bomb him for a 1% Steam Sale) and
  Furcifer (5 loot, 10% half-price sales, a gold reroll that climbs). Keepers have
  rarities; run-wide cuts multiply and round up.

- **Shops: a pop-up behind a button, wider prices, and the groundwork for
  shopkeepers** (the owner's design, 17 Oct 2026; spec §14.1, §14.4, §14.6).
  - **The shop is a pop-up framed like an event** (`ShopModal2`), opened only by
    the green `🛒 Shop` button on the offering's heading, which stays up for the
    whole visit, or by the haul screen's "Go to Shop". Nothing opens by itself.
    The shelf under the board, its `🛒 Shop ↓` pointer and the board shrinking to
    make room for it are gone.
  - **Prices go up 2 a rarity, not 1**: items 3/5/7/9, loot 2 below the item
    (2/3/5/7, never under 2). Enemies nodes and Fractures stand more bodies, so pay more gold,
    than the old ladder was set against.
  - **Shopkeepers, groundwork only.** A `shopkeepers` sheet (empty, header only),
    `tools/generate_shopkeeper_tres.py`, `ShopkeeperData`, and a per-run random
    deal of one keeper per Shop node. Columns for a keeper's pool, loot kinds,
    currency (gold or Health), sales, shelf size and free-form rule tokens are
    all wired into `ShopSystem`. No keepers are authored: the owner is going over
    the candidates.
  - **Fractures: one damage step, and the shops get dearer.** Fracture 2 is now
    +1 gold on every price; the two ×1.5 damage steps (2 and 9) are one ×2 at
    Fracture 9 ([`docs/fracture-design.md`](docs/fracture-design.md) §2).

- **Start panel: even across runs, never the same twice, and a kit per genre**
  (the owner's design, 16 Oct 2026; spec §19.3.4).
  - **Weighted by reach.** Each start is drawn in proportion to 1 / the Amulets
    inside the band from it, because a uniform draw per panel still offered
    well-connected starts four times as often as the rest. Over 1000 runs the
    most-offered start fell from 50 showings to 34 and five more starts were
    offered at all; the rest of the skew is the three-genre rule.
  - **No repeats.** None of the previous panel's three cards is offered on the
    next (`GameStats.last_start_panel`, shared by every character and slot,
    abandoned runs included), unless that would cost the Amulet a genre. A named
    seed ignores it.
  - **Starting gear.** Action opens with a weapon, Deckbuilder with two cards,
    Traditional with three unidentified pieces, Strategy with an item chest
    (pick 1 of 3), on top of the character's own kit. Each card says which.

- **Fractures: ten harder runs, unlocked per character** (the owner's design,
  15–16 Oct 2026; [`docs/fracture-design.md`](docs/fracture-design.md)).
  - **The ladder**, each level carrying every level below it: a shield fewer per
    game at 1, 3 and 5; enemy damage x1.5 rounded up at 2 and 9 (on the authored
    number, statuses on top); one more body on every arrival at 4, bosses
    included; a boss and a tier step every 3rd spawn at 6; a row taller board at
    7; a whole-board turn after every game beaten or escaped at 8. One table in
    `scripts/runtime/Fracture.gd` places them all, so a reorder is one edit.
  - **Fracture 10, the Collapse.** Beating the Amulet picks it up instead of
    winning; every game walked except the start is transmuted into one not
    played, and the run is won by arriving back at the start. One
    `GameState.goal_game_id()` now answers "where is the run going" for every
    route, distance, pressure reading, goal card, teleport and map.
  - **Unlocks and rewards.** Fracture 1 opens with a character's first win and
    each win at the top opens the next. Repeat wins pay +10% of the base 50 XP
    per level, and game and character trophies carry the highest level won.
    Custom runs pay XP but unlock nothing and win no trophy; "Skip won amulets"
    counts only wins at the current level or higher.
  - **Shown** on the character select (a 0–10 row), in the header (⟡ and the
    level), on trophies, the winning screen, Continue rows, run history, the
    character's Collection page, the board's strip, the dev panel and a new How
    to Play chapter.
  - **Dropped on the way:** "+1 hop at the start" was Fracture 9 first, and was
    measured to leave 150 of 522 owned Amulets unreachable; the doc keeps the
    numbers.
- **Transmute picks a game of any type**, not one of the same type, and the
  *Wide Traditional transmute* setting went with the rule it existed to bend.
  The off-map pool is small and lopsided by type, and the Collapse transmutes a
  whole road at once.

- **Characters have ranks too, and each rank is a song from their game**
  (spec §20.9, the owner's design, 15 Oct 2026).
  - **Same bar, same table as a game's**, filled by everything done playing as
    the character at any game: wins (100, then 50), the Amulet and perfect
    bonuses once each, and every goal once per character wherever it fell.
    `GameRanks.character_xp`, derived from `GameStats` like a game's.
  - **The songs come out of the game's own pool, on top of the game's ranks.**
    Each drawn song now remembers whose rank drew it (`radio.json`'s
    `drawn_by`), so the two counts never eat each other. The `characters` sheet
    has a new `Radio` column naming the soundtracks (blank = `Game`); Isaac's is
    both Isaac games. Regent and Rodney's games have no songs yet, so their
    ranks wait for some.
  - **Old saves backfill** wins, enemy and boss goals, own level-ups and (from
    the run history) Amulet wins. A new `character_goal_log` keeps the other
    goal kinds per character from now on, and `character_game_log` now counts
    Amulet wins and perfects.
  - **Shown** on the character picker's tiles, the Collection's character grid
    and page, a row each on the Radio screen, and on the end-of-game screen,
    where both bars now sit on the left under the title: the game's beside its
    cover and the character's under it beside their icon.
  - **The end-of-game screen drops its sentence under the headline** ("You saw
    X through.", and its escaped and lost versions) to make the room: the
    headline says how it went, and the game's name leads its rank bar.
  - **A rank of 100 or more is shrunk to fit its circle** instead of spilling
    out of it.
  - **`test_wish_bone_breaks_into_a_relic` failed about one CI run in
    sixteen.** It asserted the Wish Bone's slot was empty after it broke, but
    four relics (Caffeine Pill, Cauldron, Lucky Foot, Mom's Coin Purse) put
    loot in the pack on pickup and it lands in that slot. It now asserts the
    bone left the pack, which is what it meant.
  - **`test_game_ranks.gd` puts the save file back after each test.** Its
    record calls write the test's state to the shared save folder, and only the
    in-memory record was being restored.
  - **A game's perfects were forgotten on every reload**: `load_data` copied
    `beaten`, `amulets` and `rifts` and dropped `perfects`, so the gold star and
    the +100 XP only lasted until the game restarted. Kept now.

- **A curse landing says so again, and the combat build's state is gone.**
  - **`curse_applied` was never fired.** Only the retired 1.0 curse list
    (`active_curses`) emitted it, and nothing had added to that list since curses
    became curse goals, so a curse arrived in silence: the OBS overlay's
    "Cursed — …" ticker line could not appear, and a relic watching the hook
    could not fire. `GameState.add_curse_goal` emits it now, carrying the
    curse, and `test_events2.gd` holds it there. `curse_count()` (the `curses`
    count source) reads the curse goals instead of the empty list.
  - **The empty 1.0 curse layer is gone**: `active_curses`,
    `active_affliction_effects` and Curse of Decay's check, all of which read a
    list nothing wrote. The 1.0 curse catalog itself stays loaded, shelved as §5
    says.
  - **33 variables from the combat build**, every one only ever reset
    (and some saved and reloaded) and never read: the incremental counters, Pen
    Nib, Dead Eye's streaks, the action-mode slots, the pre-combat carryovers
    (ambush, spawns, enemy buffs, start stuns, fire), crit, regeneration, hand
    size, the chosen deck, and the combat scene / player / event-active flags
    the item-use path still tested (always null or false, so those tests are
    folded to what they always answered). A save written before this still
    loads; the dropped keys are ignored.
  - **A rare test failure fixed, not the game.**
    `test_gameloop2.gd::test_a_survivor_still_closes_in_after_the_arrivals_are_wanded_off`
    failed once in a full run (and 0 in 30 runs on its own, before and after
    this change). A body walking on shoves whatever stands in its lane a column
    (§7.3a), with the lane picked at random, and the test took the follower's
    "before" position ahead of the arrival, so the odd run that dealt the newcomer
    into the follower's lane read the shove as the follower moving by itself. It
    measures after the arrivals land now, which is what "has not moved on its own"
    meant.
  - **Checked and fine**: every effect type the current items, loot and events
    use has a handler, and all 20 triggers current loot listens for are fired.
    The effect types with no handler all belong to the 112 combat-era items in
    `data/items/`, which no current run can drop; they are only read as a
    fallback when an old save names one.

- **The 14 Oct evening upload and a dead-code sweep.**
  - **Two games and four connections.** Poly Fighter (Action) and Roguefort
    (Traditional), both 2026, take `data/games/` to **927**; Slay the Spire →
    Poly Fighter, and Caves of Qud, Dwarf Fortress and UnReal World → Roguefort.
    The Slay the Spire → Poly Fighter proof clip is an `.ogv` and a poster now,
    and its MP4 is gone. The research pass found two more for the owner to tick
    in `research/connections.csv`: Rift Wizard → Roguefort (named in Roguefort's
    own FAQ next to the two already on the chart) and Balatro → Poly Fighter
    (an interviewer's narration, so marked weaker). Neither game has a wiki yet,
    so every other kind is on record as nothing usable.
  - **593 lines of code nothing called.** 66 functions in 20 files, found by
    widening the dead-code scan in `docs/performance-backlog.md` from private
    functions to public ones and running it until it came back empty (deleting
    one round orphans the next). Most are from the combat build: GameState's
    `incremental_on_*` counters, streaks, the combat context, the event d20 in
    `Stats`. None is reached by a built-up name.
  - **Effects and rolls that several loot kinds share are written once.**
    A pill's and a potion's `gain_hp`, `gain_max_hp` and Sacred Bark scaling
    were the same lines twice, and a pill and a scroll each built their own
    teleport request; they live in `scripts/runtime/LootOps.gd` now, and each
    system's `match` arm calls it. The seven loot kinds' `roll_*` in `Data`
    (scroll, potion, card, trinket, bag, weapon, wand) were one routine copied
    seven times and are `_roll_by_rarity` / `_rarity_bucket`; the seven
    resources' identical `rarity_index()` bodies are `RarityStyle.index_of`.
    Same rolls in the same order, so a seeded run deals what it dealt.
  - **The split timer stopped re-theming itself every frame.** It set its colour
    override sixty times a second, and setting one (even to the same colour)
    makes a Label re-shape its text. Now it only changes when pause flips.
    `GameLoop2.possible_games_for` also stopped walking all 927 games to count
    them (`Data.game_count()`).
  - **Measured and found fine**, for the next pass: a warm page refresh is
    10-12 ms (the board is 4-7 of it); the first report of a run costs ~500 ms,
    all of it the offering's covers loading cold off disk; and the overlay's
    occasional 100+ ms write was cold disk reads in this container, 8 ms warm.

- **Only the front body hits, and the queue waits by its lane** (the owner,
  14 Oct). When a spawn crashes into you, the push still runs down the whole
  lane, but only the body shoved into you swings. A body waiting off the field
  now stands to the right of the lane it will walk into, takes that lane first
  when room frees, and lights its landing squares when hovered (spec §7.3a).
  A multi-cell body's single outline now has the same rounded corners as a
  one-cell body's, inside corners included.

- **The owner's second 14 Oct list: a sheet upload and eight fixes.**
  - **The sheet**: Words Can Kill → Spinny Dungeon is on the chart (the
    dev-relation row the research found), and Stumpy Stump's goal is the owner's
    "Have a defeated enemy block an attack". The owner typed it into `enemies`,
    which `apply_goals_sheet.py` writes, so `tools/_goals_stumpy_stump_wording.py`
    carried it up into `goals`. CLAUDE.md now says the workbook comes first in
    every upload.
  - **Tier badges are never cut off.** The badge hangs half off the cover's
    corner, and on the Collection's game page and the game popup the scroll
    edge and the text beside the cover cut it. `UITheme.tier_badge_room` keeps
    the overhang clear, the badge follows a letterboxed picture's corner (the
    Atlas card's floated at the panel edge), and the Collection detail is inset
    from its scrollbar, which hid the end of "Your ranking … Tier S".
  - **The game popup's cover no longer covers its facts**: `RankBadge.wrap`
    measured the frame before it had a size. The run map's game card is
    narrower (400px, a 120px cover).
  - **"Curse: Random"** on an event option whose curse is rolled (Golden Monkey
    read "Curse:").
  - **A spawn with no room shoves its lane into you** (§7.3a): the push runs
    down the shortest chain to the player, nobody moves, and the newcomer
    queues. The board plays the push down the lane, then the hit.
  - **A multi-cell enemy has one outline**, round the outside of the whole
    shape (`BattlefieldView.FootprintFrame`), with the board's squares still
    under it.
  - **Wands say how they aim before they are identified**, and every aimed wand
    previews its zap under the cursor: a ray its whole path, a square-aimed one
    where it lands (its full shape once known). This gives up the old rule that
    a mystery wand always asked for a square (docs/wands-design.md §4.2).
  - **The radio mini player** shows the cover whole, with "Song — Game"
    scrolling over smaller ⏮ ⏸ ⏭, in about the old footprint, and **every song
    plays at the same loudness**: the game listens to each one once and keeps
    its level (docs/roguelike-radio.md §6a), in the game window and on the OBS
    page alike.

- **Research now checks the developer's other roguelikes** (the owner's ask,
  14 Oct 2026). `influence_research.py new` runs a new `studio` pass: Steam's
  developer search lists every game under the new game's developer, and each
  one's tags say whether it is a roguelike. `new_games.md` lists them under
  *The developer's other games*, each with what it asks for. A chart game not
  connected becomes a `to review` row with Dev/Series `yes`, and a roguelike
  off the chart becomes a `lead`. The same check is by hand for a game off
  Steam. This replaces the old rule that a same-studio pair counted only when
  the newer game's page said so; the owner still decides each row. Its first
  find is **Words Can Kill → Spinny Dungeon** (both Typing Monkey's). aQuadiun's
  other game, Galaxy Champions TV, is an arena shooter and was dropped.

- **The owner's 14 Oct upload: two games, three connections, six relics, three
  trinkets and a boss.** **Corebreaker** (influenced by Dead Cells and
  ScourgeBringer) and **Spinny Dungeon** (by Luck be a Landlord) are on the map,
  their three proofs screenshots the sheet already named. The sheet's other
  changes were a re-sort of `characters` and `connections`, which reorders a few
  games' influence lists and nothing else. **Slime Boss** (Peglin) arrived with
  its goal typed into `bosses`, so it was authored into `goals` instead.
  `tools/_items_trinkets_slime_boss_setup.py` fills the nine Effect cells. The
  owner settled four readings before any of it was built: Smelter is a **pick**,
  Knight Cap counts **any** Shield, Wish Bone pays a random relic **at once**, and
  Dumb Bell's Strength lasts **until the next game ends**.
  - **Dumb Bell** and **Well-Done Steak** ride a new **`weapon_charged`** hook,
    fired by `GameState.charge_loot_entry` whenever a charge lands on a weapon
    from any source (+1 Strength for a game; +1 Health).
  - **Knight Cap** is the **`if_shields`** gate on `game_beaten`: `beat_game`
    reads `shields_left` (Temporary plus Shields) before the Temporary ones
    expire, and the report passes it on.
  - **Performance Based Health Insurance** (Haste) rides **`game_perfected`**,
    fired beside `game_won` on a game won with no lost run logged.
  - **Salt Shaker** reuses Snowball's `stat_gain_bonus` keyed `max_hp`, asked
    through `GameState.max_hp_gain` at every Max Health gain (effects, pills,
    potions, level-ups).
  - **Smelter** is `Passive, Charged, 3`, which the generator now reads as
    charged wherever `Charged` sits in the Type cell. Using it opens
    `SmeltChoiceModal` with the pack's passive pieces; the one picked leaves the
    pack for `GameState.smelted_loot`, keeps working from the shelf (it is an
    `active()` row with no slot), is drawn on the relic strip and is saved with
    the run. Pieces that work by position (Blueprint, the auras) are refused. It
    also doubles the trinket kind's weight in the loot roll
    (`loot_kind_weight`). `docs/loot-passives.md` §16.
  - **Bag Lunch** and **Wish Bone** break on a 5% chance when Health is lost,
    through the new **`break_into`** verb (into Lunch / a random relic). **Flat
    Penny** is a Key on 25% of gold gained, the penny family's own grammar.

---

- **The ray: Ball x Pit's ball, for Earthquake and the wands**
  (`docs/loot-passives.md` §12.1-§12.2).
  - *The aim.* `ray` is a new Aim. It is a line from the hero's spot on the left
    of the board through any square you click. The click sets the direction, and
    the line carries on past that square until it meets an enemy or a wall. With a
    bounce left, it mirrors off that thing like a ball and keeps going. With none
    left, it stops. A ray that comes back out past your side has gone home and
    ends there. **Every enemy it struck takes the effect, once each**, so a
    `bounce 1` ray that hits two enemies does its effect to both. The geometry is
    one walk over the board, `RayAim.trace`, shared by weapons and wands.
  - *Earthquake* (Ball x Pit; `ray`, `3x3`, `stun 1, bounce 1`) is the first ray
    weapon. Its 3x3 lands round **each enemy the rock hits**, not round the
    square you clicked. It is the starting weapon of **The Makeshift Sisyphus**,
    the new Ball x Pit character.
  - *The preview.* While you aim, hovering a square draws the whole path,
    bounces included, over the squares it would hit. It is the same trace the
    click fires, so the preview and the result always agree. Afterwards the
    board draws the line over what was hit.
  - *Wands aim in the weapons' words.* The `wands` sheet's `Type` column is now
    `Aim`. `Ray, Bounce 1` is the ray (nine of the twelve wands), `Non-Directional`
    is `none`, and `Random` is the weapons' `random`: a random enemy. The other
    weapon words fence the click the same way they do for a weapon.
    `WandData.targeting` became `aim`, `aim_column` and `bounce`. A clause about
    where the bolt lands runs once per enemy struck, and every other clause runs
    once per zap. An unknown wand still asks for any square, and it draws no line,
    because the line would show what kind of stick it is.
  - *Also in the upload:* The Beast (Isaac boss, 3x3, Trample), Mysterious Tree
    (20 Minutes Till Dawn, Immobile), and eight more proof clips. The goals the
    owner typed into `enemies`, `bosses`, `characters` and `weapons` are
    authored in `goals` (`tools/_ball_x_pit_upload_setup.py`), so the next goals
    push keeps them.
  - *A latent generator bug, fixed:* the weapons' cell cleaner read a bare
    `none` as an empty cell, so a weapon authored `Aim: none` would have become
    `any`. No weapon used it yet.

- **Game ranks: every game levels up, and its rank unlocks its music**
  (spec §20).
  - *The rank.* Each game has a rank and an XP bar, held by the profile, with
    no cap. A rank is 250 XP. A first win is worth 100 and every later win 50.
    The first Amulet win adds 200 and the first perfected visit (won with no lost
    run) adds 100. Each distinct goal beaten at a game pays once: an enemy by its
    tier (20 / 40 / 70 / 120), doubled for a boss, ×1.5 for a `game beaten`
    goal and ×1.25 for a counted one. Every other kind of goal pays 40. Goals
    keep their XP through a loss or an escape.
  - *XP is derived, never stored* (`GameRanks`), from what `GameStats` already
    kept. So every old save opened at the rank its record earns. Perfects are the
    one exception: they were never recorded before, so they count from now.
  - *Roguelike Radio* earns one song per rank. That replaced the "first beat,
    every 3rd beat, every 5 goals" rule. Songs already held stay held. Settings
    → Stream → **Unlock all songs** plays everything while it is on, and turning
    it off gives back exactly what the ranks drew.
  - *Where it shows.* The rank is a number in a circle at the bottom middle of
    the cover, with a thin bar under it (`RankBadge`), on the Collection, the run
    map's card, the game-choice screen, the Atlas card, the Radio screen's
    locked rows and the OBS overlay. On the Collection, the circle is flanked by
    a silver star (beaten) or a gold one (perfected) on the left and a 🏆
    (Amulet win) on the right. The end-of-game screen fills the bar from where
    the game stood when it was picked (`RankFill`), won or lost.

- **The run map's game card, the radio, the menu's art and the pack's arrows.**
  - *The game card* (`RouteLadder.node_card_body`, shared by the 🗺 map window
    and the choice popup's route) is 470px wide. Its facts stand to the left of
    a smaller cover. The cover carries the node's kind mark top-right and ⚔ plus
    the times beaten bottom-left, which replaced the `Kind` and `⚔ Beaten` rows.
    "On this route: step N of M" and "On the road to the Amulet (if you take this
    card)" are gone. The list of enemies beaten there is now a **Goals Beaten**
    button that opens `GoalsBeatenView`, the Collection game page's record of
    every goal kind as pictures, built by the same code. The choice popup's
    card was centred on the whole window and could put its title under the run's
    header bar; it is placed in `ModalScaffold.free_rect` now, as the map
    window's always was.
  - *Roguelike Radio* is the 📻 alone on the main menu as well as in the run
    header. While a song is loaded, its game's cover and ⏮ ⏸ ⏭ stand beside the
    icon (`RadioMiniPlayer`).
  - *The menu's falling art* covers the whole screen (100 pieces, up from 72).
    Pieces passing behind the button column are drawn at `BAND_DIM` of their
    alpha instead of being kept out of it.
  - *The Collection's* enemy, boss and event pages are as wide as a game's
    (`GAME_DETAIL_PANEL_W`).
  - *Directional loot* shows its arrows. `LootPassives.directions` reads
    `weapon_stun`/`weapon_retrigger` `dirs` as well as `copy_neighbour`, so
    Whetstone, Duplicator and the Hero swords have arrows, not just Blueprint.
    A pack or floor piece is picked up on the mouse press, so it can be turned
    before it moves.

- **`Map Analysis` is right again: `Map Calc`'s connection rows were off by
  one.** A row deleted from `connections` left `Map Calc` T429/U429 reading
  `connections!#REF!`, and every row below it read the connection ABOVE its
  own. That broke the edge-span histogram, the median span and the
  backward-in-time and same-year counts. The block also stopped at row 1400 while
  `connections` runs to 1526, so the last 126 connections were never counted.
  `tools/_map_calc_realign.py` rewrites every `Map Calc` formula on its own
  row, straight into the sheet XML, because openpyxl can't round-trip this
  workbook. It widens the ranges to 1200 games and 2500 connections, in
  `build_map_charts.py` too, and has Excel recalculate on open, since every
  cached value predates the fix. LibreOffice's recalculation matches all 1525
  connections row for row.

- **Roguelike Radio: 450 songs from ten soundtracks.** Darkest Dungeon 1 and 2,
  Dead Estate, Hades II, Atomicrops, The Last Spell, Moonlighter, Noita, Battle
  Brothers and Dome Keeper, from the owner's Export song list. The
  `Darkest Dungeon II` folder was given its game with
  `--game "Darkest Dungeon II=Darkest Dungeon 2"`.

- **A character's page lists the games they beaten, as covers.** The
  Collection's character page has a new **Games beaten** list (every game won
  playing as that character, `GameStats.character_game_log`, recorded beside
  the game's own tally), and **Levelled up at** is now covers too. Both use the
  influence lists' tiles: the name on hover, the game's page on a click, the count in
  the corner. Games beaten starts empty, because no older record says which
  character beat which game. Level-up notes are still written and read on the
  game's page. **A Mysterious Mask level-up** is now recorded on the game it
  was taken at, so it shows on that game's page and counts towards its radio
  songs, but it is flagged `masked` and never lists on the masked character's
  own page. That page is only about games played as them.

- **The owner's second 12 Oct upload: two games, six connections, three items,
  a body and a boss.** The sheet came from an older copy that lacked the last
  change's three Effect cells (Link Cable, Candy Bag, Scroll of Enchant Weapon);
  those were put back by rerunning their one-shot, and nothing else was missing.
  **Pax Autocratica** and **Ultra Mega Cats** are on the map (with their
  influences from Risk of Rain 2 and Cult of the Lamb), Godbreakers and Risk of
  Rain Returns gained theirs, and Kill the Brickman, Unexplored and WarpVector
  are owned. **Stumpy Stump** (Peglin) and **Baby Plum** (Isaac) arrived with
  their goals typed into `enemies` / `bosses`, so they were authored into
  `goals` instead, where the next push would otherwise have lost them. A
  `games!#REF!` in `Map Calc` A927 (left by the row insert) is fixed.
  `tools/_items_dagger_mask_duplicator_setup.py` fills the new Effect cells:
  **Ceremonial Dagger** stuns a random body on every defeat
  (`enemy_killed: apply_status stun 1 target=random`); **Ultra Duplicator**
  (`duplicate_items`) gives one extra copy of every ITEM obtained per Duplicator
  held (items only, not pack loot; it does not copy itself, and a copy is never
  copied again); and **Mysterious Mask** opens a popup of three characters, with
  their portrait and Level Up under it. The one picked adds their condition
  BESIDE the hero's, as its own row on the report that pays that character's
  reward (games-first-redesign §3.1). The popup's subtitle reads "Choose a Character and gain
  their Level Up Condition and Reward", and Mask and Duplicator have the
  owner's art.

- **Link Cable, Candy Bag, Scroll of Enchant Weapon, and the radio folder.**
  The owner's 12 Oct upload added three rows with their prose and art; this
  filled their Effect cells (`tools/_items_link_cable_candy_bag_setup.py`) and
  built what they needed. **Link Cable** (`link_loot`) makes every piece in the
  pack touch every other in every direction, the one-way rules included: a
  Whetstone sharpens every weapon, food speeds every other food, and a
  Blueprint copies every passive in the pack (the owner's pick), each copy
  counted on its own (docs/loot-passives.md §15). **Candy Bag** gives +1 of a
  random verb after each game, with a 10% chance a boss walks on (`spawn_boss`,
  steered down by Luck like every bad roll). **Scroll of Enchant Weapon** gives a
  random weapon +1 Stun for the run (`stun_bonus`, kept through moves, saves
  and evolutions). Mom's Coin Purse's `purse` tag is now `bag`.
  **The radio's music folder is the player's to pick** (Change… / Default on
  the Radio screen), defaulting to `C:\Users\Owner\Documents\Roguelike
  Roguelike\radio` on Windows. The owner deleted the `radio` sheet's `Image`
  column, so a song's picture is always its game's cover and the generator
  refuses the column if it comes back. Research now treats a weapon's goal as a
  real goal and a card game's own cards as `cards` candidates, and a
  deckbuilder's brief lists them (docs/research.md §6.1–6.2).

- **Less text on screen.** Settings is one row per setting in two columns,
  with the explanations moved into tooltips, so it fits a 720p window without
  scrolling, and Close is pinned to the bottom-right outside the scroll. The
  loot window's three instruction paragraphs became its title's tooltip
  ("Loot 5/9"). The haul screen lost the line beside its exit button, which
  repeated what the button says, and its drag hint is a tooltip now. The
  checklist headers are "Goals" / "Tick what you did:", and an offering card
  reads "5 from the Amulet". In the Collection, stepping with ◀ ▶ no longer
  shows the card at full height before it shrinks to fit, which made each
  entry look like it dropped in from above. The card stays hidden until it
  has been measured, then slides in from the side of the arrow pressed.
  The same pass then went over the menus. Custom Run's subtitle, column
  blurbs, section notes, "4–8 games" and "Ready — 921 games on the map" are
  gone or tooltips on their headings. The Radio's OBS paragraph is the "Plays
  from" tooltip, and a song whose file is missing says "File missing" with the
  path on hover. Choose Your Character, Profiles and the Tier List lost their
  subtitles to tooltips. Confirm and Begin no longer repeat the name shown in
  large type beside them, and a start card reads "8 from the Amulet" under a
  header that already names the Amulet. The Collection's loot notes are the
  sub-tabs' tooltips, an enemy card's header is its genre (with "Boss" for a
  boss), and How to Play's subtitle is gone.

- **Roguelike Radio: the owner's 1288 songs are on the sheet**, one menu song
  per game, with the tags their files lacked researched (see the commit). The
  Radio screen now lists locked songs as **one row per game** and rebuilds only
  what moved: it opened in 3.2 s with a row per song, and froze as long again on
  every new track; it now opens in about 0.3 s and a new track costs a few ms.

- **Roguelike Radio: the sheet fills itself from a folder of music.** The Radio
  screen's *Export song list* lists every audio file in the music folder,
  subfolders included, with the title, artist, album and year out of each
  file's own tags (`scripts/runtime/AudioTags.gd` reads ID3, Ogg comments and
  WAV INFO, since Godot reads none of them), and `tools/apply_radio_import.py`
  writes a row per new file. A folder named after a game is that game's songs.
  The music itself is never uploaded, only the list. A row's `File` may now
  name a subfolder. See `docs/roguelike-radio.md` §2a.

- **Roguelike Radio: favourites.** A ★ on each unlocked song's row and beside
  the title of the song playing stars it, and "★ Favourites" in the station
  list plays only starred songs, with the same queue and shuffle as any
  station. Stars are saved per profile in `radio.json`, and change nothing
  else: normal shuffle ignores them. The overlay's radio card puts a ★ before a
  favourite's title. Un-starring the song playing lets it finish. A tag may no
  longer start with `*`, which the radio keeps for its own stations.

- **Roguelike Radio: a game's first song is its menu song.** A song tagged
  `menu` on the `radio` sheet is drawn before the rest of its game's songs, so
  the first Hades song you get is Hades's menu song, and the same for every
  game that has one. With several, one is drawn first (file first); a menu song
  whose file is missing is still first. A game that already has a song draws
  no menu song first. The generator also refuses a `radio` sheet missing any of
  its eight columns, by name.

- **Roguelike Radio unlocks at random.** Songs no longer carry their own rule
  ("beat Hades 3 times"). A game EARNS songs, by one rule for every game: one
  on its first beat, one more on every third beat (3, 6, 9 …, the first beat
  counting towards it), and one for every 5 distinct goals completed there.
  Each song earned is drawn at random from that game's own songs still locked,
  files in the folder first.
  - **The sheet:** `radio` lost its `Unlock` and `Count` columns
    (`tools/_radio_random_unlocks_setup.py`), and the generator refuses a sheet
    that still has them. A row with no `Game` is never drawn.
  - **The save:** the draw is random, so it can't be worked out again from the
    counts. `radio.json` now keeps the songs drawn, per profile. An old file's
    "announced" list is read as unlocked, and nothing is ever locked again.
  - **The screen:** a locked song says what its game needs for its next song
    ("Next Hades song: beat Hades 2 times more, or complete 3 more distinct
    goals there"). It's the game that is close, not the song.

- **Research: Teamfight Tactics' augments, read in full.** All 244 augments
  on the League wiki's `TFT:Augment` page, most of them trait crests and
  team-comp stats. Five more joined The Golden Egg: Risky Moves (health now
  for gold seven games later), At What Cost (two levels now, no more choices
  in chests), Over Encumbered (a smaller pack for a while, then three
  pieces), What Doesn't Kill You (losses pay) and Switching Gears (breaking a
  streak pays). Pandora's Items is a clone on Change Pot.

- **Research: Wildermyth's events and Cataclysm's own data, read in full.**
  All 292 Wildermyth event pages were read; most are party-only, romance,
  plot or plain battles, and six more joined The Wolf Price and To Humble
  Ends: The Starseed Tree (three rungs of risk), The Gambler (you bet what
  you'd win), Splinter (a save from death that waits), Dreams of Icarus (a
  one-in-three blessing), The Unstilled Heart (gold for new pieces or health
  for better ones) and Family Business (an investment settled three games
  later). Cataclysm: Dark Days Ahead's item, effect and mutation JSON gave
  three items (Mutagenic Catalyst, Scrambler Grenade, RX12 Jet Injector),
  two statuses (Unidentified Illness, Hoarder) and three curses (Restless,
  Brawler, Illiterate). Where a source gives no odds or numbers, the row
  says which ones are ours.

- **Research, sixty-third batch, and every game in the catalog has a ledger
  entry for every kind.** The last 56 games, nearly all 2026 releases, have
  no wiki or a stub one and are marked nothing usable. All 921 games are now
  researched for goals, loot, events, characters, statuses and locations;
  what is left is depth, not coverage: Wildermyth's 300 unread events,
  Cataclysm: Dark Days Ahead's item JSON, and the rows marked `?` for the
  owner.

- **Research, sixty-second batch: 60 games, nothing usable.** Mostly 2025–26
  releases with no wiki or a stub one; Torneko's Mystery Dungeon Classic HD
  is the remake of a game already read.

- **Research, sixty-first batch: 40 games, nothing usable.** Elin's wiki is
  Ylvapedia's `Elin:` namespace (set by hand), a sandbox's stat pages;
  PokéRogue and Realm of Ink have no wiki that answers; the rest have none
  or a stub.

- **Research, sixtieth batch.** Teamfight Tactics lives in the League of
  Legends wiki's `TFT:` namespace and Shovel Knight Dig on the series wiki
  (both set by hand); they gave The Golden Egg (hatches on a timer that
  winning speeds up) and the Enchanted Slamvil (weakens the strongest enemy
  before each game). 28 games with no usable wiki marked.

- **Research, fifty-ninth batch: Wildermyth's own wiki.** Its "no wiki" was
  the official one on the game's site (`wildermyth.com/w/api.php`, 853
  articles, 304 events; set by hand). Two events so far: The Wolf Price (a
  wolf god offers a transformation that gives back what you lost) and To
  Humble Ends (destroy a cursed dagger, or keep it and pay every game). The
  other 300 events are left for a pass of their own, and the ledger says so.

- **Research, fifty-eighth batch: Shattered Pixel Dungeon and Cogmind
  checked.** Shattered's "no wiki" was the Pixel Dungeon wiki's
  `Shattered Pixel Dungeon/…` subpages (set by hand). Its six old goals had
  nothing to do with the monsters they named; four are rewritten from the
  wiki (Goo heals in water, DM-300 has an invincible phase, DM-200 can't fit
  through doors, the Dwarf Warlock weakens you), and Necromancer and Mimic
  are marked `?` as duplicates of Goblin Conjurer and Xeroc. Cogmind has no
  wiki but ships a 194 KB plain-text manual: four of its nine rows hold
  against it, five are marked `?`. 25 more unowned games marked.

- **Research, fifty-seventh batch.** DoomRL's own wiki
  (`drl.chaosforge.org/w/api.php`, set by hand) gave its level events, and
  the Armed Nuke became an event that hands out a timed goal. Gates to
  Infinity is the series' content again; 22 older games with no wiki marked
  nothing usable.

- **Research, fifty-sixth batch.** ToeJam & Earl: Back in the Groove! gave
  the Evil Elevator, a fake way forward that drops you a level, as an event;
  nineteen stub wikis marked nothing usable.

- **Research, fifty-fifth batch: 16 games, nothing usable.** Three sequels
  sit on their first game's wiki (Rift Wizard 3, Wall World 2, Sword of the
  Necromancer: Resurrection), both Touhou games on the series wiki, and the
  rest are stubs or stat pages.

- **Research, fifty-fourth batch.** HyperRogue's Hedgehog Warrior (only
  killed by stepping from one cell beside it to another) and Has-Been
  Heroes' Bobob and Dumm (twins, the survivor taking the other's immunity)
  became goals, and the Ghost Dad a clone on Vran the Sullen. Ten small
  wikis and Unexplored 2 (the first game's wiki) marked.

- **Research, fifty-third batch.** Our Darker Purpose's Cauldron Of
  Yesterdayers (a boss that pops out of one of four cauldrons) became a goal;
  eleven small or stat-only wikis marked nothing usable.

- **Research, fifty-second batch.** Unexplored's Guardian of Yendor, which
  hunts you from the moment you lift the Amulet, became a goal (escape with a
  treasure while its keeper hunts you). Curious Expedition 2 and Temtem:
  Swarm are on their first game's wiki; Book of Demons, Hell Maiden and seven
  small wikis (Kaz, Lort, Voin, Oddcore, Schism, Legend of Dungeon, Road Not
  Taken) are stat pages or empty, nothing usable.

- **Research, fifty-first batch.** Six sequels whose wiki is the first
  game's (Moonlighter 2, UnderMine 2, Hand of Fate: Hordes, Monster Train 2,
  Neon Abyss 2, Deep Rock Galactic: Rogue Core) are marked nothing new. Of
  the rest, only Vagante's Lost Adventurer (a second phase if every Rune Orb
  was found) gave anything, as a clone on Frost Jailer.

- **Research, fiftieth batch.** Six unowned games and two clones: Fear &
  Hunger's Lucky coin on Fool's Hope Charm, Magicraft's Enchanting Coin on
  Coin Gun. Blue Prince's rooms are a house-drafting rule, Guild of
  Dungeoneering's monster pages are empty templates, and Dog Witch and
  Cardinal Quest 2 are stat pages, so all six are otherwise nothing usable.

- **Research, forty-ninth batch.** SULFUR gave Ascetic Oil (damage for no
  gold) and Terrorbaum, the tree boss whose bullet rain is made of your own
  shots; Cursed Words gave the Hungry Hippo, which eats the shop's food for
  levels. Witchfire, Oaken Tower, Witch's Apocalyptic Journey and The Bazaar
  have big wikis of stat blocks and real-time triggers, nothing usable.

- **Research, forty-eighth batch: the first unowned games.** With every
  owned game done, `next` now hands out the unowned ones with the biggest
  wikis first. Elona gave Ether Disease (a status that keeps adding
  symptoms) and the Etherwind that spreads it (an event); Rampage Knights
  gave the Grand Vizir's Terrifying Transmutator (your Health becomes what
  you were missing); Dream Quest's Clone and Mime are clones on Rak'Shor
  Cultist. Stoneshard, Wayward and Sword of the Stars: The Pit have big wikis
  of stat templates and crafting materials, nothing usable.

- **Research, forty-seventh batch, and the end of the owned games.** The
  last 18 owned games marked: Touhou Crawl and ZMAngband are variants of
  games already read, Warriors: Abyss's wiki is 27 placeholder pages named
  "Character 1" to "Character 27", and the rest have no wiki. Every owned
  game (580) now has a ledger entry for every kind; the 341 games not owned
  are next.

- **Research, forty-sixth batch: 24 games, nothing usable.** All from 2025:
  Heroes of Hammerwatch II has no pages yet on the Hammerwatch wiki, Lost in
  Random: The Eternal Die and I Am Legion have stub wikis, and the rest have
  none on Fandom or wiki.gg.

- **Research, forty-fifth batch: 24 games, nothing usable.** He is Coming's
  wiki is ten empty pages; Cataclysm: The Last Generation is a fork of a game
  already read; the rest have no wiki on Fandom or wiki.gg.

- **Research, forty-fourth batch.** Shiren 6 (the Mystery Dungeon Wiki's
  `Shiren 6:` namespace) gave Aggressive Incense, which makes every body on
  the board take more damage, you included, and the Behemoth as a clone on
  Hand of the King (hurt only from behind). Metal Slug Tactics is on the
  series wiki (set by hand) with names only; 22 more marked nothing usable.

- **Research, forty-third batch: 24 games, nothing usable.** The Last
  Game's "wiki" was a romantic-comedy manga's, set to none by hand; Geometry
  Arena 2's is the first game's; the rest have none or a stub.

- **Research, forty-first and forty-second batches: 36 games, nothing
  usable.** Hack'EM is NetHack variants' content again; PlateUp! has no wiki
  that answers (plateup.wiki.gg refuses with 401, which is what wiki.gg says
  for a wiki that doesn't exist; real wiki.gg wikis still answer); the other
  34 have no wiki under their name on Fandom or wiki.gg, or a stub one.

- **Research, fortieth batch: twelve games, nothing usable.** Uma Musume's
  real wiki (umamusume.fandom.com, 1545 articles) is set by hand; its Career
  conditions would make statuses, but the wiki names them without saying
  what they do, so none was written. Ultimate ADOM is ADOM's world again;
  the rest have no wiki or a menu-only one.

- **Research, thirty-ninth batch.** Trials of Fire's wiki is 720 pages,
  but its cards are empty infoboxes; its bosses gave the Amalgam (a Husk for
  every 8 damage it takes). Heroes of Hammerwatch lives on the Hammerwatch
  wiki and 30XX on the 20XX wiki, both set by hand. Bright Nights and
  GnollHack are forks of games already read; eight more marked nothing
  usable.

- **Research, thirty-eighth batch.** Mystery Chronicle: One Way Heroics is
  covered by the original game's wiki (set by hand), which gave two bosses:
  the Dark Dragon, the Darkness that chases you across the map all game and
  can be turned and beaten, and the Demon Lord, who arrives on a clock.
  Pathos and Fushigi no Pixel Dungeon are NetHack's and Pixel Dungeon's
  content again; nine games with no wiki marked nothing usable.

- **Research, thirty-seventh batch: Cataclysm's own data, FTL's wiki.**
  Cataclysm: Dark Days Ahead's seven old goals checked against the game's
  monster JSON on GitHub (raw files answer; the API doesn't): five hold,
  Zombie Hulk and Mi-go marked `?`. FTL's wiki was hidden by the catalog's
  short name and is set by hand; its three old rows hold, and it gave the
  Black Market Weapons Trader as an event. Don't Starve Together (the Don't
  Starve Wiki, by hand) gave the Antlion as an event and Klaus as a clone on
  Vran the Sullen. Hoplite's two rows have no source and are marked `?`.
  The 2008 Shiren is now marked under its catalog name.

- **Research, thirty-sixth batch.** Shiren 4's Day and Night became a
  status, Night: your weapons deal 1 damage, enemies hit harder, and
  everything they drop is better. Explorers of Sky's Primal Dialga checked
  against the Mystery Dungeon Wiki and holds. Final Fantasy Fables:
  Chocobo's Dungeon recorded by hand on the Final Fantasy Wiki. The DS
  Shiren remake and Explorers of Time are the games already read; ten more
  marked nothing usable.

- **Research, thirty-fifth batch.** Pokémon Mystery Dungeon: Red and Blue
  Rescue Team's four old goals checked against the Mystery Dungeon Wiki's
  `Rescue Team:` pages: three hold, Groudon's "ten times your health" has
  nothing behind it and is marked `?`. Powder's Baezl'bub row checked against
  the game's own About page (it holds, black heart and all). Slash'EM's black
  market, through the NetHack Wiki, gave One-eyed Sam as a shopkeeper.
  Nine games with no wiki or a name-list wiki marked nothing usable.

- **Research, thirty-fourth batch: the Mystery Dungeon namespaces, and IVAN's
  wiki.** The Mystery Dungeon Wiki keeps each game in its own namespace, and
  read that way the item lists gave six rows: Torneko 2's Change Pot, Magic
  Castle's Healing Jar and Absorb Jar (bags and a jar that seals an enemy's
  ability for you to borrow), Asuka's Staff of Exchange (your Health and an
  enemy's swap), and a Mixer event from Shiren 2's Cross-Mixing. Its monster
  pages are stat templates, so no goals came from them. IVAN has a wiki at
  attnam.com with no working API; `?action=raw` reads it (noted in
  `docs/research.md` §8), and it gave the Kamikaze Dwarf and a clone on
  Gurdy. Infinite Space III's "wiki" was PlatinumGames' Infinite Space, set
  to none by hand.

- **Research, thirty-third batch, and Wildfrost's real wiki.** Wildfrost's
  five goal rows were written from search summaries; `wildfrostwiki.com` (453
  articles, set by hand in `research/wikis.json`) showed three of its
  "enemies" are bosses and that none of the five goals matched what the wiki
  says. All five rewritten (the true final boss, a boss that splits when hit,
  a boss fight in waves, one that hits the whole team, one that marks where it
  will strike), plus Overburn and Ink as statuses and the Gnome Traveller as an
  event. Legend of Keepers' Priestess turned out not to heal: she swaps a
  Penalty for a Bonus, and her goal says so now (marked `?`). Heavy Bullets
  gave Rotten Life and Ritual Blade. Nine stub wikis marked nothing usable.
  Also: research entries 30–32 put back in order in this file.

- **Research, thirty-second batch.** Exit the Gungeon, Going Under, Guidus,
  Tower Tactics: Liberation, Loot River, Swarm Grinder, Dungeonmans, Kingdom:
  New Lands, Super House of Dead Ninjas, Fury Unleashed, Gordian Quest and
  Hadean Tactics: 2 new rows, 1 clone. New: Going Under's Canbassador (hit it
  so it drops its own bomb) and Tower Tactics' Risky Upgrades (pay now, gain
  later). Dungeonmans' Gelatinous Cube is marked `?` (the wiki says only that
  its champions split), and its Mysterious Pool went onto NetHack's Fountain.
  Kingdom: New Lands' wiki was the manga Kingdom's and is set to none by hand.

- **Research, thirty-first batch: twelve small wikis, nothing usable.**
  TombStar, The Ouroboros King, Facehand, Greedland, Metal Unit, Wall World,
  Megabonk, GONNER2, Lumencraft, Gunlocked 2, Eldritch and Immortal Redneck
  were each read page by page (their categories show almost nothing). They
  hold overview stubs, infobox shells or percentage bonuses, so every kind is
  marked with the reason and no rows were written.

- **Research, thirtieth batch.** Flinthook, Synthetik, The Last Spell,
  Iratus, Sword of the Necromancer, Heat Signature, Tangledeep, Golden Light,
  Mana Spark and GoNNER: 4 new rows, 1 clone and 2 old goal rows checked
  (The Last Spell's Archivist fixed: you stop his ritual; Tangledeep's
  Champion marked `?`, no such page). New: Tangledeep's Pandora's Box (loot
  now, tougher enemies for the rest of the run), The Last Spell's Runestone
  (a unit you break to blast what's near it), Flinthook's Devil's Lodge (a
  curse for a chest), and Golden Light's Meat Cop, who turns up when you
  exploit a loophole. These wikis are small, and most kinds are marked with
  nothing.

- **Research, twenty-ninth batch.** The Flame in the Flood, West of Dead,
  Evolings, Hades II, GearHead, Dungeons of Blood and Dream, Loop Hero, Tower
  of Guns and Ziggurat 2: 5 new rows and 7 old goal rows checked. Loop Hero's
  five hold (each is summoned by a card you place), and Hades II's Hecate
  holds; Charybdis is fixed, since you fight her tentacles and she swallows
  nobody. New: West of Dead's Fifth Time Lucky (every fifth swing hits hard),
  Evolings' Super Glue and Jar of Ghosts, Loop Hero's Oblivion card (wipe a
  square, tile and all), and Polluted Water from The Flame in the Flood.

- **Research, twenty-eighth batch.** Ziggurat, Fights in Tight Spaces, Void
  Bastards, Into the Breach, Kingsway, Inkbound, The Ground Gives Way and
  Fairy Tail: Dungeons: 5 new rows and Into the Breach's 3 old goal rows
  checked (Psion, Scarab and Spider Leader all hold). New: Into the Breach's
  Vek Hormones (enemies hurt each other more) and Attraction Pulse (the board's
  first pull), Void Bastards' Kittybot (a meowing decoy that explodes), The
  Ground Gives Way's Scroll of the Grave, and Kingsway's Bell of the Dead.
  Inkbound's wiki pages are empty templates, and the Fairy Tail wiki found is
  the anime's, so both are marked with nothing.

- **Research, twenty-seventh batch.** Hellcard, Just King, Dungeon Clawler,
  Dungreed, We Need To Go Deeper, For The Warp, Halls of Torment and Elden
  Ring Nightreign: 6 new rows, 2 clones and 4 old goal rows checked. Most of
  these wikis are stat tables (Hellcard's 1000+ cards, For The Warp's ship
  parts, Dungreed's 118 weapons), so most kinds are marked with nothing.
  - **Old rows:** Prickwood and the Marching Ghost hold. Dungeon Clawler's Bee
    Queen doesn't exist (its bosses are moths, Prickwood, a tank, a squid and
    Melimon), and Halls of Torment's Possessed Effigy only moves when you look
    away, which repeats NecroDancer's Ghost; both are marked `?`.
  - **New:** the Coin Gun (a weapon that spends a Gold a swing), the Ticking
    Bomb, Just King's Golden Ticket (a shelf of Rare pieces) and its Bard in
    the Pillory, We Need To Go Deeper's Rose (you never lose Max Health), and
    Gladius, Beast of Night, a three-headed boss for the dog tag.

- **Research, twenty-sixth batch.** Griftlands, Inscryption, Luck be a
  Landlord, Wizard of Legend, The Legend of Bum-Bo and Forward: Escape the
  Fold: 13 new rows, 3 clones and 14 old goal rows checked.
  - **Old rows:** Inscryption's six, Wizard of Legend's Chaos Cyclops and
    Forward's two Daemon Masters hold. Griftlands' five had been written
    from the game's systems (negotiation, grudges) rather than from the
    characters: Kashio is now "Pay off a debt" (she is a debt-broker) and Arint
    "Find an enemy's weakness before you fight it" (you can probe her in a
    negotiation); Fellemo, Plocka (a merchant you never fight) and Jake
    Smuggler (no page) are marked `?`.
  - **Neighbours:** Luck be a Landlord's Chicken (lays eggs beside it) and Cat
    (drinks the milk beside it, the first cat piece and a use for dairy).
  - **Events:** Inscryption's Campfire, where survivors eat what you warm too
    often (on the Repeat grammar), and its Mycologists, who fuse two of a
    kind; Griftlands' Wandering Chef and a Jake selling RPGs by the road.
  - **Also:** Inscryption's Special Dagger (a strong hit that costs you an
    eye) and Fish Hook (an enemy changes sides), Wizard of Legend's Adorable
    Mimic and Armor of Greed, Griftlands' Sal and its Yotes (dogs in packs),
    and Bum-Bo's Gizzarda, a boss whose weakness changes with every hit.

- **Research, twenty-fifth batch: the first games the second wiki pass
  found.** Dungeons of Dredmor, WazHack, Hand of Fate, Hand of Fate 2,
  Gumballs & Dungeons, Gunfire Reborn, Vampire Survivors and Jupiter Hell:
  15 new rows, 3 clones and 12 old goal rows checked.
  - **Old rows:** nine hold (Diggle, Blink Batty, Lord Dredmor, Jack of Dust,
    King of Scales, The Dealer, Elite Kappa, Abyssal Serpent, Turret).
    Vampire Survivors' Death is now The Reaper, who comes when the clock runs
    out (the old goal said level 30, mixing up the 30-minute timer with a
    level). Jupiter Hell's Former Human is its own Former Grunt. The Amalaric
    Sniper is marked `?`, since nothing on its page is about aimed shots.
  - **Weapons:** Love and Hate, Jupiter Hell's twin revolvers, each better
    beside the other; and Vampire Survivors' Cross with its Heaven Sword
    evolution, which needs the live Clover, so it can ship the day the Cross
    does.
  - **Curses as a resource:** Gunfire Reborn's 3rd Time Unlucky (strong, and
    every third chest curses you) and Evil-Devouring Sword (Stun for every
    curse you carry); Hand of Fate 2's Fickle Fate and Gambler's Insurance.
  - **Events:** Hand of Fate's Devil's Wager and Cursed Gambler, and Hand of
    Fate 2's goat, which you may pet five times.
  - **Places:** Dredmor's Lutefisk Statue (tithe food to a fish god) and Anvil
    of Krong (a weapon enchantment you gamble on), Gumballs & Dungeons'
    Machine Altar, and WazHack's Gnome Train, a unit that clears its row on a
    timer.

- **Research, twenty-fourth batch, and most "no wiki" games have one after
  all.** UnReal World, Torneko's Great Adventure, ADOM, Castle of the Winds,
  Zangband, Linley's Dungeon Crawl, Shiren the Wanderer (1995), Shiren GB,
  both Chocobo's Dungeons, Cthangband and Tales of Maj'Eyal: 20 new rows,
  6 clones, and 13 old goal rows checked.
  - **Wikis:** ADOM's lives at ancardia.fandom.com and Tales of Maj'Eyal's at
    te4.org, names the finder can't guess, so both are now `KNOWN_WIKIS`.
    UnReal World's was simply missed. The Mystery Dungeon Wiki covers every
    Torneko and Shiren game, one namespace each. `docs/research.md` §8 now
    says where to look before writing "no wiki".
  - **Every no-wiki game, looked for again:** the first run had met
    Fandom's rate limit, and this one found wikis for 155 of the 580. Wikis on
    record went from 326 to 504. 106 of them are owned games not yet
    researched, Vampire Survivors, Inscryption and Griftlands among them, and
    `next` now offers them first, as the owner's best-documented-first order
    says. Two finds were the wrong thing and are set to none by hand
    (fable.fandom.com is Lionhead's Fable, underdogs.fandom.com a film). 19
    Mystery Dungeon games (Torneko, Shiren, Pokémon) now point at their
    namespace on the Mystery Dungeon Wiki, and the Chocobo games and Castle of
    the Winds at the Final Fantasy Wiki and StrategyWiki. Larn and Fatal
    Labyrinth turned out to have small wikis (33 and 11 articles) after
    batch 23 marked them from other sources.
  - **Old rows:** Kranach, the Cat Lord, Ukruk, Bill the Stone Troll, the Grand
    Corruptor, the Rak'Shor Cultist, Mamel and Pacorepkin hold. Fixed:
    Keethrax (a druid among animals, not a curser), the Weirdling Beast (heals
    itself, never to full) and Torneko's Drakee, which is Dracky, a monster that
    moves at random. Marked `?`: the Emperor Lich (nothing on its page raises the
    dead) and the Gitan Mamel (it joined the family in the DS remake).
  - **New:** two Mystery Dungeon staves (Pain Sharing, Postpone), the
    Discount Armband, the Bread Scroll, the Division Jar and the
    Transmogrification Chest (two bags, a thin sheet), Bufu's Cleaver and
    Bill's Tree Trunk (weapons), Tellervo's Gift (safe only beside fire), the
    Potion of Raw Chaos (ADOM's corruption) and the Empty Bottle. Also the
    Copycat and Cryshale; Rescue the Cute Dog, Iron to the Bog and Zangband's
    Chaos Patron; the Alchemist; a Grave to rob; and two shopkeepers, Kaltor
    (fight him for his chests) and Olaf (buys junk).

- **Research, twenty-third batch: the first owned games with no wiki.**
  Beneath Apple Manor, Rogue, Moria, Hack, Larn, Mission: Thunderbolt, Omega,
  Dragon Crystal, Fatal Labyrinth, Cave Noire, ToeJam & Earl and Ragnarok,
  every wiki kind each: 38 new rows and 5 clones. With no wiki, the sources
  were the games themselves: Rogue 5.4's, Moria's and Larn's source code,
  Beneath Apple Manor's 1982 manual, a 1993 Mission: Thunderbolt tips file and
  a long Omega FAQ. Sega Retro turns scripts away, so the two Sega games got
  little.
  - **Old rows:** Rogue's Xeroc and Aquator both hold against `fight.c`.
  - **Goals:** the Purple Worm (fall back from a fight and come back to finish
    it), the Manor Ghost (only magic hurts it), the Wraith (lose a level and
    earn it back), Creeping Gold Coins, the Icky Lump (farm a breeder) and the
    Trifid.
  - **Loot:** six scrolls, a thin sheet (Hold Monster, Sleep, Punishment's
    iron ball, Gem Perfection, Annihilation, Word of Recall); the Sonic
    Screwdriver (the first piece that stands in for a Key); the Discombobulator
    weapon; a Stone to Mud wand; a Potion of See Invisible; Rose Bushes; and
    three trinkets: the Ring of Slow Digestion (food beside it needs fewer
    charges), Elvish Waybread and the Dragon Egg, which hatches as you level.
  - **Places:** two shopkeepers (Moria's Mauglin the Grumpy, who haggles;
    Omega's Pawn Shop, where everything is already identified), four objects
    (the College of Larn, the Autodoc, ToeJam & Earl's Wiseman and Opera
    Singer), a Rust Trap tile, the Sphere of Annihilation unit and David's
    Treasure Zoo.
  - **Events and the rest:** the Larn Revenue Service, Omega's Autoteller,
    Santa, Cave Noire's Adventurers' Guild and the Golden Apple; ToeJam as a
    hero; Confused, Lunarity and the Overeating curse.
  - **Clones:** Brain Scan, Disenchantress, the Stasis Bag, Lil' Devil and
    Ragnarok's Blacksmith, onto rows that already said the same thing.
  - **ToeJam & Earl has a wiki after all** (toejamandearl.fandom.com, 213
    articles); the first run missed it while Fandom was rate-limiting.
  - **Not written:** a false Golden Apple that kills you. One search summary
    claimed it, and no page reachable from here says so.

- **Research, twentieth batch, and the end of the owned games with wikis.**
  Hell Clock, Maze Mice, Merge Maestro, Noobs Are Coming, The Royal Writ,
  Skull Horde, Asgard's Fall, Bad North, Bounty of One and Angband: 4 new rows,
  1 clone and 5 old goal rows checked. Every owned game still waiting now has
  no wiki, starting with Beneath Apple Manor, Rogue and Moria.
  - **Angband's old rows:** Grip, Wormtongue, Boldor, Sauron and Morgoth all
    hold. Its fandom wiki is a 30-page stub, so they were checked against the
    game's own `lib/gamedata/monster.txt` on GitHub, which is the primary
    source anyway.
  - **New rows:** Tetraphobia (Maze Mice; every 4th game, from the 4th on,
    Stun 4 to everything), the Duplicator (double your best weapon), the
    Cursed Vase (Merge Maestro; a destroyed piece comes back) and the Educated
    status (The Royal Writ; its blows heal you).
  - **Clones:** Bounty of One's True Survivor, on Flawless.
  - **Nothing usable:** Noobs Are Coming's and Skull Horde's wikis are almost
    all stubs, and Hell Clock's relics are percentage stats.

- **Research, nineteenth batch.** Battle Shapers, Moonring, Mortal Sin, Slime
  3K, Talented, The Rogue Prince of Persia, Wizard of Legend 2, Conquest Dark,
  Crush the Industry and Die in the Dungeon: 8 new rows and 3 clones. None of
  these games had older rows to check.
  - **Goals:** the Wind Magistrate (Battle Shapers; choose which boss to fight
    next, each Overlord growing with the order) and the Cockroach (Die in the
    Dungeon; overkill it and it revives, so defeat it with exactly the damage
    it had left).
  - **Loot:** the Dented Pot (a weapon of random strength), the Large Red
    Button (less Max Health, full heal every game) and the BerserKing
    Sandwich (healing you win back by fighting).
  - **Events:** Oath of Light (Mortal Sin; a run-long vow from three) and the
    Roly Poly Dice Collector (it takes pieces off your hands for nothing).
  - **Statuses:** Exposed (one blow finishes it, for a Shield).
  - **Clones:** Mortal Sin's Hunter's Mark, the Rogue Prince's Shield Giant and
    Die in the Dungeon's Jester.
  - **Nothing usable:** Moonring's Deaf status repeats the live Banshee goal
    (mute the game). Slime 3K, Talented, Conquest Dark and Crush the Industry
    gave nothing new.

- **Research, eighteenth batch.** Deck of Ashes, Spirits Abyss, BPM: Bullets
  Per Minute, Mainframe Defenders, Star Renegades, Across the Obelisk,
  Pawnbarian, Roguebook, Ember Knights and Mothergunship: Forge: 10 new rows,
  1 clone and 5 old goal rows checked. Most of these wikis are small (12 to 68
  articles) and several are stubs, so each was listed page by page.
  - **Old rows:** Ember Knights' Praxis holds (on doom mode he summons the
    minibosses). Four are now `?`: Plague Bringer and The Architect (Ember
    Knights' DLC ends on Arch Praxis instead), and Across the Obelisk's Wolf
    and Houndmaster. None of the four has a page.
  - **New rows:**
    - Goals: the Demon Golem (Pawnbarian; defeat an enemy that can only be hurt
      from a distance).
    - Loot: the Last Resort Ammo Cap (a hit fully charges the pieces next to it)
      and the Apple (bakes into a pie beside a fire piece).
    - Characters: the Capyzerker (a capybara whose rage fills as it's hurt) and
      Hildr (a BPM Valkyrie; fire only on the beat).
    - Statuses: Buffer (shrugs off the next status).
    - Shopkeepers: Huginn (a loyalty card: the shelf grows as you spend) and
      Arlan (whose sign you can smash for a coin).
    - Places: the Offering Pit (pieces back at the same rarity) and the Repair
      Gel unit.
  - **Clones:** the Restock Paddle Cap, on Box of Holding.

- **Research, seventeenth batch, and Monstrum's real wiki.** Devil Spire,
  Cursorblade, Crown Trick, Red Rogue, Coin Crypt, Sproggiwood, Monstrum,
  Renowned Explorers, Mothergunship and Chrono Ark: 16 new rows and 4 clones.
  Most of these wikis have no categories that match a kind, so each one's full
  page index was listed and read from there.
  - **Monstrum's wiki was wrong.** `monstrum.fandom.com` belongs to Monstrum
    RPG, a different game by Monstrum Studios. Team Junkfish's horror game is
    `themonstrum.fandom.com`, now set by hand in `research/wikis.json`.
  - **Goals:** The Brute (hide from an enemy until it gives up looking for
    you) and Abaddon (learn a skill from an enemy you defeated).
  - **Loot:** the Alchemy Ring (a used piece stays, 1 in 3), the Identity
    Crisis Potion (be a random character for a game), the Scroll of Pottery
    (a row of enemies becomes pots), Tuuri's Lucky Coin (reroll a chest),
    the Alchemist's Vial (potions work twice) and the Spikeball Launcher.
    From Chrono Ark: the Sun and Moon Shards (the highest and lowest weapon in
    the pack), the Black Rabbit Doll (gold from the run before) and the Cursed
    Pharos Mask.
  - **Other kinds:** the Claim Ghost event (take a piece out of the loot pool),
    the Deity Statue (walking past costs too), the Green Leaf tile and the
    Campfire (rest, or melt two pieces into a better one).
  - **Clones:** Red Rogue's Altar of Chaos and Balrog, Renowned Explorers'
    talk-it-down fights, and Crown Trick's nightmare statue.

- **Research, sixteenth batch, read more closely.** Dome Keeper, Downwell,
  Solitairica, Dreamscaper, Everything is Crab, Ship of Fools, Deep Dungeons of
  Doom, Cryptark, Crab God and Haste: 15 new rows, 6 clones and 2 old goal
  rows checked (Dome Keeper's Tick and Driller hold). This batch read every
  list page each brief names and searched each wiki before writing "nothing".
  That found Dreamscaper's keepsakes, which the brief never showed, and
  HASTE's items in a Lua module. `docs/research.md` §8 now says to do both.
  - **Goals:** the Turtle (beat an enemy by jumping on it; nothing asked for a
    stomp), Burlypup (beat something adorable), Fear (a boss that personifies
    an emotion), Krabken (survive a boss fight until something else ends it)
    and the Undead Moose (hit the opening right after its attack).
  - **Loot:** Youth (one more choice from every chest), White Elephant (a
    random piece out, a Rare in), Sturdy Target (ranged hits double, the rest
    halved), Piñata (bombed enemies drop twice), the Umbrella weapon (every
    third swing pushes), Detachable Tail (a Decoy when you're first hit), the
    Empty Plastic Bottle (comes back filled when sold), The Dark Chest (a
    curse that a boss lifts) and Contract of Mutual Pain.
  - **Other kinds:** the Exchange Room (keys for bombs and back).
  - **Clones:** the word-overlap sweep caught two of this batch's own rows.
    Dome Keeper's Repellent repeated A Glimmer of Hope and its Engineer
    repeated UnderMine's Peasant, so both went on as clones, with Combos,
    Rest in Pieces, Map of Myriodd and Trick-or-Treat.

- **Research, fifteenth batch: mostly clones.** Beat Blast, Sky Rogue, Shogun
  Showdown, Rift Wizard, Octogeddon, Sundered, Brutal Orchestra, AK-xolotl,
  Paper Planet and Voidigo: 5 new rows, 6 clones and 4 old goal rows checked.
  New: the Dreadnought (Sky Rogue; beat a boss by hitting its weak point, which
  nothing asked for yet), Conjure Memories (a scroll that recharges every usable
  piece), Lucky Helmet (1 in 3, a hit doesn't land), Bronzo (a stranger who
  comes back asking for twice as much each time, and pays out only if you never
  refuse) and Drash (Voidigo's amnesiac hero, whose level-up is playing one).
  Six bosses and heroes repeated a candidate's idea and went on as clones:
  Kowa the Coward, Sato the Stagemaster, Meg & Byte, the Treasure Plane,
  Octogeddon himself and Voidigo's beacon-locked bosses. Of the old rows,
  Shielder and The Shogun hold. Grappler and Prismancer are `?`: neither wiki
  has a page that confirms them. AK-xolotl's and Paper Planet's wikis are
  nearly empty, and the ledger says so.

- **Research, fourteenth batch, and Batomon Showdown read off its own site.**
  Batomon Showdown, Caveblazers, Source of Madness, Nubby's Number Factory,
  Shotgun King, Crawl, Spiritfall, Nova Drift, Blade Assault, Abyssus and
  Astronarch: 9 new rows, 7 clones and 1 old goal row checked. Batomon has no
  MediaWiki, but batomon.com is a community companion site with a page for
  every trinket, trainer and event, and `research/wikis.json` now says so by
  hand. From it: Fake Diamond (gold the next time you lose a game), Link Cable
  (every piece in the pack counts as next to every other) and two events
  (Genius Inventor, Baby Basilisk). Elsewhere: Blessing of the Slug (whatever
  hurts you is Slow), Pickle Rat (food that rerolls a shop), the Glaciate
  status (frozen, and shatters if pushed into the edge), the Statue of Kismet
  (take one gift, or grab both and fight more) and Crawl's Homing Spike Block,
  the first unit that moves. Shotgun King's White King goal ("grows when
  cornered") has nothing behind it on the wiki and is `?`. Seven pieces that
  repeat a candidate went in as clones instead: Black Bishop, Wand of Gust,
  Greedy Gloves, Purple Egg, Broken Figurine, Paragon Relic and Overturned
  Caravan.

- **Research, thirteenth batch, and the wikis running out.** Spelunky 2,
  Nordic Ashes, Colt Canyon, Crying Suns, Conan Chop Chop, Astrea: Six-Sided
  Oracles, Despot's Game, 33 Immortals, Have a Nice Death and CleanFall: 4 new
  rows, 2 clones and 6 old goal rows checked. Most of these wikis keep names
  without effects or behaviour, so there is little to translate. Of Spelunky 2's
  old rows, the Golden Monkey is a friendly character, not an enemy, and the
  Witch Doctor's sacrifice goal is wrong (it curses you through an effigy); both
  are `?` for the owner. New: Immunity Destroyer (statuses work on bosses), two
  events (A Dragon, a dice roll written as a joke; Mr. O'Shah, boons with a
  curse on a delay) and the Allergy status (healing hurts). Colt Canyon's
  tamable dog and its escape after the final boss went in as clones of
  Cerberus and Mithrix.

- **Research, twelfth batch.** OneBit Adventure, Roboquest, Blazing Beaks,
  Absolum, Ravenswatch, Dungeon Drafters, Boyfriend Dungeon, Curse of the Dead
  Gods, Rift Wizard 2 and Spelunky Classic: 10 new rows, 1 clone and the
  check of 10 old blind goal rows. The wikis this far down the list are thin
  (Roboquest, Blazing Beaks and Dungeon Drafters keep names without effects),
  and Spelunky Classic and Rift Wizard 2 share their series' wikis with games
  already researched. Of Curse of the Dead Gods' eight old rows, Dreadful
  Offspring was wrong (they teleport and shoot lightning; nothing multiplies)
  and Headless Guardian repeats the live Pacer; both, and the loose Malok paal,
  are now `?` for the owner rather than rewritten into another repeat. Spelunky
  Classic's Snake goal had nothing behind it and is now a plain "Defeat a
  snake". New: The Interloper (close a portal), Fool's Bounty (a curse on
  opening chests), The Crow (a shopkeeper who buys your cursed pieces) with
  Infected Bandages to sell her, Punish Ball, the Glass Shrine (a boss
  rematch), Valeria (a dateable dagger), and the Ostrich, Scarlet and Karl.

- **Research, eleventh batch, the thinnest yet.** Beneath Oresa, Rabbit and
  Steel, Dice & Fold, Turnbound, Dicefolk, One Way Heroics, HoloCure, Rogue
  Heroes: Ruins of Tasos, Dave the Diver and Alina of the Arena: 17 new rows
  and 3 clones. Each wiki's main page was checked first (the Archons lesson);
  all ten are the right game. The yield is low for three reasons: card and
  stat-item games whose pieces have little identity of their own (Dicefolk,
  Alina, most of Rabbit and Steel), wikis with no enemy pages, and HoloCure,
  whose characters and bosses are real streamers' personas and were left out
  on purpose; only two of its generic items were taken. Highlights: Goblin
  Shark (catch an enemy alive), Bankrupt Gambler (lose a bet), Black
  Retribution (a curse on landing killing blows), Spreading Infection (a
  curse card that doubles if you throw it away), Eat Me! Cake (a positional
  food piece), Plushie (damage that lands a point per turn), the Executioner
  and Dave, and Bancho Sushi (serve a whole shift). One Way Heroics gave
  nothing: its signature darkness that eats the level behind you repeats two
  candidates already.

- **Research, tenth batch.** Balatro, Super Auto Pets, 20XX, Ratropolis,
  Cultist Simulator, CloverPit, Dead Estate, StarVaders, Muck and Picayune
  Dreams, every kind: 37 new rows and 9 clones, a thinner batch than the
  last because half of these games have no enemies to speak of (CloverPit,
  Cultist Simulator, Super Auto Pets) or no wiki pages for them (Ratropolis,
  StarVaders). The three games with old blind goal rows got their check:
  of Balatro's six, The Water was wrong (it removes discards, not
  consumables) and The Ox too (it takes your money, you don't spend it); of
  Muck's five, Gronk forges nothing (he fights with a sword in each hand)
  and the Woodman is a neutral trader, not a tree; Super Auto Pets' Sloth
  held. All four are fixed in place. Balatro gave no new goals, since twelve
  of its blinds are live or candidates already, but six loot rows, among
  them Gros Michel and the Cavendish that only exists once it has gone
  extinct, and the Ankh. Other highlights: Kur (beat a boss, then use its
  power on the next, the Mega Man rule), The Glitch (be fooled by a fake
  crash), Diver (follow coordinates to buried treasure), Ratropolis' Cry of
  Widows and A Rat in Debt, CloverPit's ATM (pay a debt before its
  deadline) and Drawers (a locked bag that keeps pieces safe), Checkmate (a
  junk card that becomes a boss if you forget it), Cultist Simulator's Dread
  (a status cured by doing something you enjoy) and Cordelia, Dead Estate's
  shopkeeper. The overlap sweep caught one repeat: Dead Estate's Pierrot was
  word for word For the King 2's Clown, and is now its clone.

- **Research, ninth batch: the ten best-documented owned games left.** Risk
  of Rain Returns, Returnal, Crab Champions, Atomicrops, Quasimorph,
  Disfigure, Revita, Archons, Barony and Candies 'n Curses, every kind: 69
  new rows and 24 clones. The Archons wiki was the wrong one:
  archons.fandom.com is a tabletop game's wiki, and it passed the main-page
  check on 178 item pages. It is now set by hand to no wiki, and Archons was
  researched from its Steam page (one character, The Archons: two heroes on
  one controller).
  Disfigure's enemies are named by code (M1B1), so it gives no goals, and
  Risk of Rain Returns mostly repeats Risk of Rain, so only what the remake
  adds was used. Keys, the thinnest resource, got the most: Keycard (a
  marked enemy carries one), Key Retriever, Key Liquifier (keys into Max
  Health), the Contact Light location and the Hungry Locks curse. Other
  highlights: Returnal's Suit Malfunction (a curse, with the idea of lifting
  it by a task instead of a timer) and Parasite (a pickup that shows its
  Buff and Debuff before you take it), Quasimorphosis (eating meat calls the
  monsters), Hoarder's Backpack (a bag that empties every chest into a pack
  you can't drop from), Participation Trophy (four of a kind in a 2x2 merge),
  Deervil's Den (a devil's deal whose price is a hunter until you're hit),
  Tony the crab shopkeeper, the Health Totem (Max Health doubles or halves),
  and the Electropylon Driver (two pylons and a fence of lightning). The
  word-overlap sweep before committing found two repeats in this batch:
  Golden Gun played exactly like Neon Abyss's Battle Pass, and Revita's
  Acceptance was a stricter Concierge (Dead Cells). Both are now clones of
  those rows. The other 22 were clones from the start, most of them on
  existing rows, among them two revives (Astronaut Figurine, Mysterious
  Flower) on Dio's Best Friend and Proteron on the Priestess.

- **Research: Tainted Grail: Conquest and Slay the Spire 2, the two largest
  wikis left, and each was the wrong wiki.** Conquest's guessed wiki
  (taintedgrail.wiki.gg) is The Fall of Avalon's, a first-person RPG. Its
  real one is taintedgrail.fandom.com, now in `KNOWN_WIKIS`, and it has 257
  articles, not 3,823. From it: five events (Hanging Tree, A Wrinkled Creature,
  Insane Worshippers, Pied Piper, Futhark), Vran the Sullen and the Wooden
  Flute, with the Fountain of Health as a clone of the Magic Font. Slay the
  Spire 2 shares the Slay the Spire wiki, whose categories are all StS1. Its
  own content sits in `Module:Relics/StS2 data` and the Event2Nav template,
  read directly: four new relics (Sword of Stone, Wongo's Mystery Ticket,
  Beating Remnant, Toy Box) and two events held to "exceptional only" (The
  Merchant???, a counterfeit shop, and Endless Conveyor, a sushi belt for
  pushing your luck). A wiki marked `match: check` needs this look before
  it's researched.

- **Research, eighth batch, the first under the Clones rule.** Nowhere
  Prophet, Cobalt Core, 20 Minutes Till Dawn, Morimens, Ring of Pain,
  Soulstone Survivors, Banners of Ruin, Realm of the Mad God, Backpack Battles
  and Deep Rock Galactic: Survivor: 29 new rows and 14 clones. These wikis were
  thinner than batch seven's. Morimens is a gacha game with nothing usable,
  Realm of the Mad God gave only clones, and Deep Rock Galactic: Survivor's
  wiki is the main game's, so only its shared Glyphids were used. Its six
  blind goal rows were checked there: the Praetorian's was wrong (an open
  mouth, not mining), and the other five were right. Highlights: the Time
  Weaver ("Beat a game without reloading a save"), four Cobalt Core events
  (Your Old Friend Dracula, The Duplitron, Black Hole, and Ship Shuffler, which
  scrambles the pack), the Batgun and Dagger with their evolutions Vampiric
  Bats and Molten Dagger, Ring of Pain's Swapper and Create Exit, and Banners
  of Ruin's Arena bet. Overlaps went into the better row's `Clones`: LoneStar's
  Magic Show is now a clone of The Duplitron, and Brotato's Buffer of
  Deep Rock Galactic's Warden. `check` misread a clone whose game name holds a
  colon, and now reads the game from the parentheses.

- **Research: overlapping ideas become clones, not second rows.** Every
  candidate sheet in `tools/Research.xlsx` has a `Clones` column (after
  `Needs`). When two candidates overlap in goal or mechanic, the more
  interesting one is the row, and the other is written into its `Clones` as
  `Name (Game): how it differs`, so the idea stays on record and the owner can
  swap them. Before this, the loser was dropped and only the ledger remembered
  it. `research.py check` holds each clone to that shape and to a real game.
  `sync` still takes the owner's edits from a workbook built before the
  column existed: a row with empty `Clones` also matches the hash taken
  without it. Tested with a tick and a cell edit on the pre-column workbook:
  both came through, no clash. The rows already written haven't been folded
  in yet (docs/research.md §6, rule 3). The same pass fixed two
  mistakes from batch seven that CI's goal audit would have failed on: tier
  `3-High` is the goal sheet's word, not `3-Hard`, and an unsure goal row is
  `?`, not `check`.

- **Research, seventh batch.** Brotato, Streets of Rogue, Dark Devotion, Neon
  Abyss, Pixel Dungeon, SpellRogue, Curious Expedition, LoneStar, Backpack Hero
  and Crypt of the NecroDancer, every kind: 93 new rows. Seventeen blind goal
  rows were checked against the wikis. Five were wrong and are fixed: the Monk
  lays eggs and keeps its distance, the Cop is about bribes rather than
  pacifism, NecroDancer's Ghost only moves while your back is turned, Deep
  Blues is a chess army rather than a daily run, and King Conga is about his
  conga lines rather than his crown. Four more are marked `check`: the
  Mother (an elite, not a wave-20 boss, and the wiki gives no behaviour), the
  Farseer, the Minotaur, and the Skeleton, whose goal repeats the live Bony. Highlights:
  seven curses (four from Dark Devotion, three phobias from Curious
  Expedition), the Keygun (the first piece that makes keys), the Tesla Gun
  and its upgrade the Loki Gun, two push-your-luck events built on `Again`
  (Fortune Favors the Brave, the Gambling Mole), Baz the shopkeeper, and four
  tiles and units (Tree, Killer Plant, Oil Slick, Bounce Trap). Neon Abyss has
  no goals (its monster names come from image files) and LoneStar no loot (its
  treasure pages hold only an ID). Before committing, each game's rows were
  compared with every candidate and live row by word overlap. That found
  eight repeats in this batch's own drafts. Six were dropped, among them the
  Free Item Voucher (The King is Watching's Free Coupon), Enraged (Brogue's
  Discorded) and the Hydra Body (Hades' Bone Hydra), and two goals were
  reworded; the ledger names each one.

- **Proof clips: one file per clip, and no MP4 left behind.** The 38 proof
  clips cost 767 MB of the checkout, half of it twice over. Each clip was kept
  as the owner's MP4 *and* the `.ogv` the game plays, though Godot never reads
  an MP4. And the 38 clips were only 27 videos: five had been uploaded under
  several names (the Be My Horde interview five times, the Tiny Rogues podcast
  five times), 11 extra copies, because a proof's name could only say one
  connection. Both are fixed. A
  proof's name can now list every influencer it proves, joined by one hyphen:
  `boneraiser_minions-death_must_die-halls_of_torment-necrosmith-the_unliving---be_my_horde.ogv`
  is one file for five connections (ids never contain a hyphen, so the name
  still splits one way only). `tools/convert_proof_videos.py` now deletes each
  MP4 once its `.ogv` is made and checked to run the full length. A new clip
  takes its connections off any older clip that had them. The checkout's clips
  went from 767 MB to 274 MB (27 files), and the shipped game's from 384 MB to
  274 MB. The game no longer builds a proof's path from the pair: it reads the
  folder once with `DirAccess` (about 4 ms), taking `.import` off the way
  `MenuFallingArt` does for a shipped build. `ResourceLoader.list_directory` was
  tried first and dropped. It took about 60 ms, and it reads a stale `.uid` as
  the file it belonged to. A clip merged or renamed outside the editor leaves its
  old `.uid` behind (it is gitignored, so a pull never removes it), and the
  listing then put a clip that no longer exists in place of the real one. The
  suite caught that on the first run. `tools/proof_videos.json` is gone, since there is no MP4 left
  to hash. The sheet's `Proof` column proposes a shared name for every group of
  rows whose Source is the same YouTube video or Spotify episode into the same
  game: 70 cells across 24 groups still waiting on a clip, the largest being
  Crab Champions' seven influences in 111 characters. Names are capped at 150
  characters (`tools/_proof_names.py` says why: 255 per file name everywhere,
  minus the 49 Godot's import cache adds to a poster, minus Windows' 260-
  character path limit). The MP4s are still in git history, since each arrived
  in an upload commit; this shrinks the checkout, not a full clone.

- **Research, sixth batch.** Young Yangus, Monster Train, Caves of Qud
  (goals only; its other kinds were done in the pilot), Dicey Dungeons, One
  Step From Eden, Children of Morta, Skul, Boneraiser Minions, Astral Ascent
  and Nuclear Throne: 33 new rows. Twelve blind goal rows were checked, and
  five of them were wrong on the wiki. Caves of Qud's Slog has nothing to do
  with carrying liquids; it spews the one it stands in. Nuclear Throne's
  I.D.P.D. hunt you for being too strong, and Big Dog's overkill goal
  described nothing it does. Big Dog's real trait, sleeping until woken,
  repeats Darkest Dungeon 2's Dreaming General, so that row is gone. Skul's
  Chimera repeated Curse of the Dead Gods' stitched creature. These wikis are
  thinner, so most games got only a few rows, and every kind with nothing
  usable says why in the ledger. Young Yangus has a single row: the Dragon
  Quest wiki's sections for it are empty headers (the game was Japan-only
  until a fan patch last week). New weapons include the Guillotine and the
  Frozen Lance, which share live goals ("Behead an enemy", "Freeze an
  enemy").

- **Research, fifth batch.** Spelunky, Rogue Legacy, Slay the Spire, Hades,
  Rogue Legacy 2, Darkest Dungeon 2, Star of Providence, Risk of Rain, For the
  King 2 and A Robot Named Fight!, every kind: 119 rows. The blind goal rows
  were checked as before. Slay the Spire had 14, Risk of Rain 5, Rogue Legacy
  2 had 4. Risk of Rain's Parent never grabs and throws you; it hunts whoever
  killed its child, and the Child is live. Its Providence goal repeated the
  live Strength status. Four rows were dropped because they repeated
  earlier candidates: Slay the Spire's gremlin and Mystic, Hades' Asterius,
  and Rogue Legacy 2's Jonah. Two wiki notes record where a shared wiki keeps a
  sequel's pages. Darkest Dungeon 2's item lists live in templates, and For
  the King 2's pages carry an "(FTK2)" suffix.

- **Weapons and evolutions are asked of every game.** Loot research now
  always looks for weapons (`weapons`, aimed per `docs/loot-passives.md` §12)
  and evolutions (`evolutions`, §13). Candidate rows carry the sheet's own
  columns in `Extra`. `research.py check` refuses an unknown Aim or Outcome,
  and an evolution whose Requirement 1 is not a live or candidate weapon. The
  per-game brief gets a "Weapons and evolutions" section, and a game with
  neither has to say so in its ledger note. All 30 games researched before
  this got the pass. There are now 50 weapon and 14 evolution candidates.
  Gungeon's guns and synergies, Ball x Pit's evolved balls and Star of
  Providence's Unique weapons supply most of the evolutions. Where a game
  hands its weapon over ready-made, the row says the evolution reading is
  ours. `research.py` also waits out wiki.gg's rate limit (a 200 with
  `ratelimited` in the body, which used to read as "no page").

- **Research, fourth batch.** The King is Watching, Enter the Gungeon, Breach
  Wanderers, Aethermancer, Azure Dreams, Ball x Pit, Scourgebringer, Patch
  Quest, Battle Brothers and Peglin: 70 rows. Smaller wikis meant fewer
  rows per game. Breach Wanderers has none at all: its wiki is Lua data
  modules with no descriptions or lore, and the ledger says so. Gungeon's nine
  blind goals were the worst so far: four bosses filed as enemies, and four
  goals the wiki doesn't support. Keys and curses got more to do: Flynt
  takes keys, the Lock-a-doora eats one, Cursula sells at half price plus a
  curse. Two overlaps from earlier batches were caught on the way and fixed.
  Commencement's "Go to the moon" repeated the live "Go to a Moon".
  Aethermancer's wolpertinger repeated Curse of the Dead Gods' stitched
  creature. The checker used while writing rows now also reads location goals,
  curse conditions and weapon goals, which is where the first one hid.

- **Research, third batch.** Cult of the Lamb, For the King, Moonlighter,
  Noita, UnderMine, Brogue, Dead Cells, Slice & Dice and Risk of Rain 2, every
  kind: 130 rows. The blind goal rows came out worse here than in batch two.
  Five bosses were filed as enemies (Dead Cells' Giant, Time Keeper and
  Dracula; Risk of Rain 2's Aurelionite and Xi Construct). Brogue's
  "paralytic bloat" isn't in the game. Several goals described something that
  doesn't happen: Mithrix destroying a moon, Selt's weak tail, the Warden of
  Yendor guarding the deep. Each is now fixed to what the wiki says the
  monster does, with the old idea moved to the body it fitted where it had
  one (Selt's weak spot to Ponzu, the Goblin Conjurer's summon goal to Brogue's
  Spectral Blade, Dead Cells' timed doors to an object). Slice & Dice's Demon
  has no wiki page, so it is marked `?` to check in game. Keys finally have
  things to spend them on (Dibble's door, Brogue's vault), and there are four
  more shopkeepers: Sho'guul prices relics in curses, Newt in Lunar Coins.

- **Research, second batch.** Mewgenics, The Binding of Isaac (original and
  Rebirth), Darkest Dungeon, Death Road to Canada and Dwarf Fortress, every
  kind. Most goal rows from the blind pass needed work: Isaac's 21 were
  re-filed (eight are Rebirth/DLC bosses), eleven rewritten to what the monster
  does, and three flagged; Darkest Dungeon's Bone Courtier was a stress dealer,
  not a summoner. The thin areas got the most: the first board objects as
  units and tiles (Mewgenics' cactus, decoy, tesla coil and tombstone; gas,
  tar and magma; a cage trap), two things that spend keys (Isaac's Key Master,
  Darkest Dungeon's Locked Display Cabinet), four more shopkeeper ideas,
  ten events (Baphomet, Death, the Devil and Angel Rooms, the Strange Mood…)
  and a stinky body for the Dross location that has been asking for one.
  `tiles` and `units` are research targets now, and `page --raw` reads wikis
  that keep their substance in templates. The owner's Diablo → Halls of
  Torment source (an archived interview with a proof) is in `diablo.tres`.

- **How research picks what to take, and the first batch.** The owner set the
  method: a candidate must be recognisable (its own name and flavour), work on
  top of any game, not duplicate anything live or proposed (one row, from the
  game that made it most famous), and fill a gap or plug into an existing
  system. Ideas that need a new mechanic are allowed and flagged. Every kind
  gained `What it is there` / `Builds on` / `Needs`, and `research.py inventory`
  lists everything the game has by system, so those choices are made against
  it. The 80 goal games written blind are back in the queue as `redo:`
  (check, fix, then add). The research sheet now keeps up with the workbook by
  itself: `import-games-godot.py` ends with `research.py sync`, and a pair the
  owner added that disagrees with its research row is listed under "Needs a
  look". First batch: NetHack, Dungeon Crawl Stone Soup, Diablo and Don't
  Starve, every kind: ~100 rows, including the first shopkeeper ideas (Izchak
  and Tristram's four), the first vampire body (Vlad), the first key sources
  (Skeleton Key, Rune of Zot), and new tiles and units flagged in `Needs`.

- **One research system, eight kinds.** Research used to be three systems in
  three shapes: influences in a markdown doc, goal-enemies in a paste-queue CSV,
  tag suggestions in `tools/Research.xlsx`, each with its own idea of "done".
  `tools/research.py` is now the single entry point for connections, tags, goals,
  loot, events, characters, statuses and locations ([docs/research.md](docs/research.md)).
  Candidates live in `research/<kind>.csv`, in the target sheet's own columns
  plus `Why it fits` / `Source` / `Confidence` / `Status` / `Owner` / `ID`. The
  owner reviews them in `Research.xlsx` (a sheet per kind, `Owner` yes/no), and
  `sync` brings their edits back row by row against a hidden hash of each row as
  built, so an owner edit and a session edit to the same row are reported rather
  than one silently winning. One ledger (`research/ledger.json`, game × kind)
  replaces `tools/influence_researched.json`. The old candidates moved word for
  word: 307 goal rows, and every line of `docs/influence-candidates.md` as 585
  rows, one per pair a line proposes. The workflow also changed: the goal rows
  were written from search summaries because the wikis were unreachable, and
  they answer now. `research.py wikis` found a wiki for 333 of the 921 games
  (`research/wikis.json`, each judged by name and by its main page, which caught
  three name collisions: a TV show, a web series and a Ragnarök fan wiki).
  `brief` and `page` read them. A Caves of Qud pilot wrote 20 rows across loot,
  statuses, locations, events and characters. The porting steps now hand off to
  `research.py new`, which starts every kind for the games just added.

- **Four Isaac relics, two cards and four games from the October upload.** The
  relics (Book of Revelations, Latch Key, Mom's Key, The Book of Sin) and the two
  cards (VIII - Justice, 2 of Spades) arrived with Descriptions and blank Effect
  cells. The relics generated `.tres` that read right and did nothing, and the
  blank cards made `generate_card2_tres.py` refuse the whole sheet.
  `tools/_items2_isaac_keys_books_setup.py` writes their DSL. Two pieces are new:
  `one_of A | B | …` (The Book of Sin's one-of-five, a flat draw Luck does not
  steer) and `base_chest_bonus: N` (Mom's Key: a beaten game's own chest point is
  worth 2, shown as its own term in the haul screen's sum). Card `gain_stat gold`
  now goes through `change_gold` so the purse repaints. "Shield" on all of them is
  the pool that stays, as The Hierophant's is. The games (Devil Peach Soda,
  Moonsigil Atlas, Star Wars: Galactic Racer, Touhou: Red Empress Devil) are
  imported with their new connections and proofs. They were researched and
  nothing first-hand turned up (`docs/influence-candidates.md` §6), and their tag
  suggestions are in `tools/Research.xlsx`.

- **The starting games are random now.** The Amulet was already a uniform draw;
  the three start cards were ranked by early-branching score, which put the same
  hubs on most panels (253 distinct starts on 900 cards, top ten 30%, Hack 'Em
  one run in seven) and nearly always offered Action and Strategy. Now the genre
  trio and each card's game are uniform draws inside the same rules (band, route
  floor, three genres), and the panel needs at least two different distances
  rather than as many as possible (`RunGraph.SPREAD_MIN_DISTANCES`) — hunting for
  a third over-picked the few games at rare distances. Measured: 336 distinct
  starts, top ten 14%, all four genre trios about equally common. Spec §19.3.3.

- **Luck lowers the lost-run spawn, and the enemy statuses match the goal they
  ride.** A lost run's chance of standing a body up now goes through the same
  Luck roll as every other bad outcome (`Stats.roll_chance`, `Favour.LOW`): a
  coin per point, each heads another roll, the body walks on only if every roll
  hits — 2 Luck turns the 50% rung into ~28%. The free first rung and the certain
  last one are untouched, and the button and boss warning quote the
  Luck-adjusted number. On the statuses: an enemy-side side can now be worded
  twice (`any_time "…"` in the effect DSL), and the screens pick by the body's
  `Ticked`. **Speed** on an any-time body reads "you must do it within 3 hours of
  starting the game" instead of promising a win; **Bleed**'s bonus reads "you
  didn't intentionally heal before clearing it". **Stun has no in-game effect
  any more** — both goal sides are gone (its `goals` row with them), so it only
  makes a body skip turns, and the `quiet_stun` bookkeeping that existed for its
  bonus row is deleted. Burn's `instead` stays instant on a `game beaten` body.
  The bonus-row tests in `test_overworld2` moved from Stun to Marked.
  **The first lost run is no longer free**: the ladder is now 25%, 50%, 75%,
  certain (was 0%, 25%, …), which gives Luck work on a game's first lost run
  too (2 Luck makes that 25% about 10%). **Spider Kitten has no ability** for
  now — its `Infliction (1, Stun)` put a Stun on the player that does nothing.

- **The tag export moved to Settings, and covers every game.** Settings →
  Game tags → *Export tags for all games* writes all 917 games to
  `tools/tag_edits.json`, each with the tags it has in game and what was added
  or removed there; the path is shown beside the button to copy. The editor's
  footer now only counts the pending edits and points at Settings.
  `apply_tag_edits.py` still writes only the differences, never a game's full
  list, so a tag typed into the sheet in Excel since the last import is never
  undone by an older export.

- **Tag games in game, and send the tags to the sheet.** A game's tags are
  editable on the Collection's game page and on the run map's game card: its
  tags are chips with a × to take one off, "+ Tag" opens every tag in use as
  one-click chips plus a box for a brand-new one, a tag added in game is drawn
  in ember until the sheet has it, and a sheet tag taken off stays on view,
  faint, to be put back. The new `GameTags` autoload (the 28th) lays these edits
  over the baked `GameData.tags`, per profile like the owned ticks, and they
  count at once: `EventSystem.games_with_tag` reads it, so an event can send the
  run to a game tagged a minute ago. The sheet is never written from the game.
  The editor's Export writes the pending edits to `tools/tag_edits.json`;
  `tools/apply_tag_edits.py` writes them into the `games` sheet's Tags column
  through `_xlsx_surgery` (checked end to end: all 8 charts and 1771 formulas
  intact) and re-imports, and on the next load the game drops every edit the
  baked data now carries, so the pending count empties itself. `set_cells` now
  keeps a replaced cell's style. `test_game_tags.gd` covers the store, the
  routing, the reload, the self-emptying, the export and both screens.

- **New games get researched every time, and tags get suggested.** Two tools
  the owner asked for. **`influence_research.py new`** researches only the games
  added since the last pass: `tools/influence_researched.json` (checked in)
  dates every researched game, `import-games-godot.py` lists the ones missing
  from it after every import, and `new` runs the scans that work from the cloud
  (Steam store text and announcements, itch.io, studio sites, Reddit, Bluesky,
  YouTube) over just those, into one report per game. Its list of "influence
  claims naming no chart game" is where a roguelike the chart lacks turns up.
  `new --mark` records them once the findings are written up. CLAUDE.md now says
  porting games means doing this unasked. Its first run, on the eighteen games
  above: two weaker lines on Conquest Dark, text sources for Kingdom: New Lands →
  Crab God and Noita → Lumencraft, and Teleglitch as a roguelike the chart lacks
  (all in `docs/influence-candidates.md`, none in the sheet). Two bugs fixed on the
  way, both in the shared scan code: the claim pattern's `tribute` matched
  "attribute", so every patch note about an attribute read as an influence
  claim; and a source that gave up (Reddit, after five minutes of Arctic
  Shift's "slow down") left every queued game to sit out the same five minutes,
  about ninety minutes for eighteen games. **`tag_research.py`** writes
  `tools/Research.xlsx`, its own workbook: for each game, which of the sheet's
  31 tags its Steam tags, store text or title point to, with the evidence and a
  strength, plus Steam themes several games share that no tag covers yet. Each
  rule is scored by how many of the already-tagged games it finds. It never
  touches `Roguelikes.xlsx`; the owner's yes/no in its `Owner` column survives
  reruns. First run: 399 suggestions over 295 games, 167 of them strong.

- **Eighteen new games and fourteen new connections from the owner.** New on
  the sheet, with their covers: Blade Assault, Blood Dungeon, Change: A Homeless
  Survival Experience, Conquest Dark, Crab God, Devil Spire, Full Metal
  Schoolgirl, Kaz, Kingsway, Lumencraft, Orbital Bullet, Pinball Storm: Lokanta,
  Prime Monster, Pro Jank Footy, Ratatan, Scarlet Skips, Source of Madness and
  Stray Path (eleven of them owned). Blood Dungeon comes in on six rows from
  Messhof's Campaign Mode interview (20 Minutes Till Dawn, Downwell, Megabonk,
  Risk of Rain, Spelunky Classic, Vampire Survivors); the others on one or two
  rows each, every one but Vampire Survivors → Pinball Storm: Lokanta with a proof
  already in the folder. Ten of the eighteen have no connection yet. ADOM →
  Ultimate ADOM is now a Dev/Series row. The owner re-sorted `connections`, so
  most touched `.tres` files only change the order of their arrays. The Crab God
  clip is converted, and `proof-missing.md` is hand-patched with the one new
  line: its generator needs the capture report, which lived in the last
  session's container. 917 games, 1505 connections; the Atlas skies are re-baked.

- **Four new games, 24 new connections, five newly owned games and 45 proof uploads
  from the owner.** New on the sheet: Lost Eidolons: Veil of the Witch, Rogue
  Blight, Fushigi no Pixel Dungeon and Slayblade, with their covers. Newly owned:
  Deep Rock Galactic: Survivor, Lootplot, Time Survivors, Word Play and
  Slayblade. NetHack → Dungeons of Dredmor (RogueBasin's) is gone, replaced by
  four first-hand rows from Gaslamp's interview (Linley's Dungeon Crawl,
  Torneko, Lost Labyrinth, Dwarf Fortress), and its capture was removed with
  it. Popup Dungeon → Aces & Adventures is now a Dev/Series row. Three of the
  proof clips had been uploaded to the repo root and were moved into
  `images2.0/proof/`. `linley's_crawl---…` was renamed to the game's id, and
  an unnamed Steam screenshot (Dice a Million's dev naming Balatro, Isaac and
  Inscryption) now proves Balatro's and Inscryption's rows. All 20 new clips
  are converted. 13 candidate lines are ticked, and `proof-missing.md` is down
  to 412. 899 games, 1491 connections; the Atlas skies are re-baked.

- **The stream overlay's map (`map.html`) matches the in-game map.** Each box
  is the game's cover filling the box (cropped from near the top), with the name
  on a dark band along the bottom. The node kind is a badge straddling the
  top-right corner in its own colour. `Here` / `Amulet` / `Beaten` / `Rift` is a
  tag in the top-left corner. Columns spread over the height instead of clumping
  in the middle. They are ordered by `RouteLadder.order_layers`, and each inner
  box is nudged by the same `RouteLadder.jitter` the game uses, so a route looks
  the same on stream as on screen. `ObsCompanion` sends each box's `kind`,
  `kind_name`, `kind_color` and `nudge` along with it. `check_overlay.js` has
  two new checks: one for the corner badge and one for the spread.

- **The map redesign: the optimal path is a left-to-right map of covers, and
  the game popup gives it the room.**
  - **The map runs left to right** (`RouteLadder`): one column per step, each
    column's games spread over the whole height and nudged off the grid by a
    hash of the game, so the same route always looks the same; columns are
    ordered to cross as few arrows as possible. The old top-to-bottom ladder of
    name boxes could not fit a route's widest layer (a median of 7 games, 14 at
    the 90th percentile) across a 16:9 window, so most names were ellipses.
  - **Every box is the game's cover**, cropped from just below the top where
    titles sit, with the name along the bottom on a fade in the box's role
    colour (blue for you, ember for the Amulet, gold for an offer, near-black
    otherwise). Every name on a map shares one size. The node's **kind marker is
    a badge straddling the box's top-right corner**, and the arrows point at the
    middle of each box. Wide boxes keep the ⚔/⛓ badge (top-left), and every box
    has those counts in its hover.
  - **Sized to its room**: the map window (now up to 1200 wide) and the popup
    both hand the map their space, and it fills it on both axes. Over the star
    chart the window still draws the map at its natural size, so the sky keeps
    its room. The map window and the popup lost their legends.
  - **The game popup**: the map takes the whole right-hand side, with the ✕ on
    its corner; the "★ OPTIMAL" heading and its sentence are gone. On the left,
    under the title: the node's kind for every kind (`$ Shop` replaces the shop
    banner, whose text is now that line's hover), connections with
    "nearby shops / champions" under them, "Gain +5 Temporary Shields" with the
    shield's art, and one record line, `⚔ Beaten N times · M enemies ›`, which
    opens every enemy beaten at that game, marking the ones approaching now. It
    replaces the card's "Beatable:" pips (`OfferingCards.beatable_row` is gone).
    **Enemies approaching** are rows in the checklist's format with ❤/⚔, plus a
    `?` row per body rolled on arrival; the two hint lines about bodies walking
    on are gone. **Rate this game** moved to the buttons. The proof thumbnail
    is smaller and the left column narrower, to give the map the width.
- **Two tests that failed now and then, fixed.**
  `test_the_starts_are_different_distances_when_the_graph_allows_it` measured
  the best possible spread at the ordinary route floor whatever floor the panel
  was built at; with rifts on the generator tries the raised `RIFT_FLOOR` first,
  and a panel built there has fewer starts to choose from. The overworld now
  keeps the panel's floor (`_start_floor`) and the test measures at it.
  `test_a_scramble_redeals_the_rift_cards` depended on lifetime rift tallies in
  `user://`: the rotation deals the least-used rift game first, so when earlier
  runs left one game below the rest, every table led with it. The test now runs
  on emptied tallies and restores them after.

- **Pinning a game to route through is gone.** The map window and the Atlas
  card no longer offer "⚑ Route through here", the Atlas loses its "⚑ Pinned"
  button, legend chip and marker, and every map
  (the map window, the game popup, the Atlas sky and the stream overlay's
  `map.html`) draws the shortest road and nothing else. Removed with it:
  `GameState.route_waypoint` (an older save that still carries the key loads
  fine and ignores it), `RunGraph.route_dag_via` / `route_length_via` (callers
  use `shortest_path_dag`, and the plain distance is the new
  `RunGraph.route_length`), the map window's pin bar, detour cost and
  `set_waypoint` / `clear_waypoint`, the Atlas's `route_changed` signal and pin
  marker, and the overlay payload's `waypoint_depth` and per-rung `pinned`. The
  overlay checker's awkward-route fixture marks a rift rung where it used to mark
  a pinned one. Ladders still key rungs by (depth, id): it costs nothing.

- **A UI pass from the owner's notes.**
  - The opening screen is shorter: the banner reads "Amulet Game" over the
    game's art, name, genre and year (the "reach it and clear the goal" line is
    gone, since it was wrong), and the roads sit under one heading, "Choose an
    Entrance".
  - Bodies no longer blink out while the board moves. A body that moved was
    hidden from the first frame of the playback, but its slide ghost only showed
    once its own slide began and was freed between turns, so it vanished for the
    strike beat, between turns, and for any later turn it stood still in. There
    is now one ghost per body, visible for the whole playback.
  - Identical bodies still share one checklist row, but the row now has one box
    per body, in board order. Hovering a box lights that body on the board, and a
    lit body now gets an outline drawn over its picture as well as under it.
  - The ❤/⚔ badges stay inside the body's side edges. The preset's drop margin
    was also pushing the row out sideways, and on a narrow body the font now
    steps down until the row fits (`BattlefieldView.fit_stat_font`).
  - In the pack, the purple tile behind a piece is see-through, so the bag under
    it shows. The art is bigger (`LootSlot.ART_BIG`), and the name and Use button
    are laid over it (`LootGrid._overlaid`).
  - The chests on the haul screen show only the relics' pictures. Hover a picture
    for the details; the Take button names the one you've selected.
  - A trinket offered on its own on the table no longer reads "Unidentified" with
    a "Read Scroll now" button. It had no Preference, which the layout read as
    unknown, and `use_verb` falls back to "Read Scroll" for any kind it doesn't
    name. A known passive piece now shows a "Passive" chip, and only pieces that
    can be spent get a "… now" button (`LootDropModal._spent_from_the_table`).
    The pack's Use/Zap/Swing pills are smaller again (micro font, 38px).
  - Charged loot (Garlic and the other foods) shows `⚡have/need` in a readable
    size. It now does so anywhere the piece is drawn, not only in the pack
    (`LootPassives.entry_progress`).

- **A shop no longer pushes the page past 720p for some characters.** With a shop
  (or the machines) under it, the board drops to small cells and its width is
  set by the hero's shield row: five shields left the pressure strip's small
  print ("Amulet 5 hops away — Distant · boss in 2 spawns · Low difficulty") room
  for one row, three didn't, and the second row it took was 17px more than the
  page has. `test_the_page_still_fits_the_window_with_a_shop_on_it` failed on
  about one seed in three for that reason. While a panel shares its column, the
  board now holds that row open (capped at the field's width budget; the shop
  panel already holds the column wider). A new test stands the shop page up at
  one, three and five shields.

- **The `connections` sheet says what still needs a proof.** `Proof` (F) now
  holds every row's file name, existing or not, so a new screenshot is saved
  under a name copied from the cell; a new `Needs Proof` column (G) is `Yes`
  where a non-Dev/Series row has no proof (295 rows today). Both come from
  `tools/proof_column.py`. Imported with it: Super Auto Pets → Winnie's Hole,
  and seven new proofs, six of them clips (converted). The interviews and
  podcasts scan finished all 508 games it qualifies for
  (`docs/influence-media.md`).

- **Ten new connections and 57 proofs from the owner.** The sheet's new rows
  (Diablo, Hades and Noita → Sephiria; Diablo and Darkest Dungeon → Runeborn; FTL
  and Hades → Beyond the Long Night; Desktop Dungeons → I Am Overburdened; Inkbound
  → Monster Train 2; Isaac → Tape to Tape) are imported, plus three sequel rows
  marked Dev/Series and new sources for the Roboquest and Slay the Spire →
  UnderMine rows. The proofs had been uploaded to `images2.0/proof/proof temp/`,
  where neither the game nor the proof tools look, so they were moved up a
  folder. Seven had ids the game would never match (`sepheria`,
  `…_dungeon_master`) and were renamed. Slay the Spire → UnderMine's clip is
  converted, Dungreed → Sephiria gets the same screenshot as Diablo's (it names
  Dungreed too), and 21 candidate lines now on the sheet are ticked.

- **Proofs can be clips.** The owner's new proofs include ten videos (Tiny Rogues'
  podcast, Hungry Horrors' dev stream). Godot only plays Ogg Theora, so
  `tools/convert_proof_videos.py` turns each `<pair>.mp4` into a 720p `<pair>.ogv`
  plus a `<pair>.poster.jpg`; the game's proof slot shows the poster with a ▶ and
  plays the clip over the popup on a click. `proof_column.py` and the missing-proof
  list count clips as proofs, and CI checks every MP4 has been converted. The
  sheet's two new connections (Hades → UnderMine 2, Diablo → Tiny Rogues) and the
  Hungry Horrors row now naming Don't Starve Together are imported; two proof
  files were renamed to their games' ids (`don_t_starve_together`, `pok_rogue`).

- **Rifts, step 4: Rift Keys** (`docs/rifts-design.md` §8). While you hold a key
  (`GameState.keys`), every slot the offering leaves empty is dealt a **rift
  card**: a connectionless game and the game exactly two hops away its rift would
  lead to, shown as `🗝 RIFT` with `N away → Destination`. Taking one spends a key
  and opens the rift **one way**: the rift game is laid hanging off its destination
  only, so it can never shorten anything, and its bodies are rift bodies (×2). A
  Scramble re-deals the cards, game and destination both; Bash knocks the game out
  of the pool and Transmute turns it away, each re-dealing the card. The popup
  says what the key buys and draws the route through the rift. Key sources in
  items and loot are still the owner's to place. The key count sits with the other
  charges under the offering (`🗝 Keys N`), and a key gained while the offering is
  up deals its rift cards at once.

- **Rifts, step 3: rift enemies** (`docs/rifts-design.md` §6–7). The bodies a
  rift game stands up carry a `rift` mark for as long as they stand, wherever
  they follow you: they **hit for ×2**, and when they fall they drop **two pieces
  of loot** and bank **double chest points**. Beating a rift game doubles the win's
  own chest point too; gold is unchanged. The mark is saved with the body.
  **Bash on a rift keeps the rift** and swaps the game inside it for another rift
  game, closing it only when the pool is empty. **Dash** never lists a rift game
  and no **teleport** lands on one. The checklist marks rift bodies with `🌀` and
  quotes their real damage, the enemy card says why it is doubled, and a rift
  card's popup states the deal.

- **Rifts, step 2: rifts look like rifts** (`docs/rifts-design.md` §9). A rift
  game's card in the offering has a **swirl** behind its cover
  (`shaders/rift_swirl.gdshader`, domain-warped noise in a cold teal on deep
  violet, slowly turning), showing as a ring round the art, plus a teal frame and
  `🌀 RIFT` in the flag line, all without adding a row to the 720p page. Its popup
  has the same swirl, and a step into or out of a rift shows **"Rift: no known
  influence"** where the proof would be, so a rift never reads as an unsourced
  influence. On the route ladder and run map a step through a rift is a **dashed
  teal line** and a rift game's rung is ringed in teal with a `🌀`. The OBS overlay
  gets a `rift` flag on the current game, road stops and map rungs, and rings a
  rift game's cover in an animated CSS swirl. `🌀` was added to the shipped emoji
  subset.

- **Rifts, step 1: every run pulls a few connectionless games into the map**
  (`docs/rifts-design.md`). A rift is an off-map game joined to two map games
  that were already exactly two hops apart, so it **never shortens a path**: the
  start band, Amulet pressure and teleports read the same distances as before,
  measured as zero moved distances over 80 seeded runs. What a rift does is widen
  a route by one game.
  - **Path rifts** (one a run on the start cards' optimal routes, a second only
    if a card still needs one; measured: one in every run) let the start
    panel hold a **higher route floor of 6**, falling back to 5 only for Amulets
    that need a rift to be usable at all. That rescues **12 of the 14 owned
    Amulets refused before** (the deckbuilder cluster around Slay the Spire) and
    Slay the Spire itself on the full catalogue; owned Slay the Spire and
    Serpentcoil Island stay refused by decision. **World rifts** (10 a run) pair
    up dead ends hanging off the same hub, at most two per hub.
  - Rift games favour games never rifted before and skip last run's
    (`GameStats.rift_count` / `last_rifts`), are always Enemies, are never the
    Amulet or a start, and leave the off-map pool while laid. Rifts always leave
    each genre **two off-map games for Transmute**, which swaps within a genre and
    has as little as one Traditional game to draw on.
  - **Transmute on a rift game** gives another random rift game of any genre; the
    slot keeps its two rift links.
  - `RunGraph` lays the run's rifts over the adjacency; generation always measures
    the bare map. `GameState.rifts` is saved with the run and cleared on reset. A
    **Rifts** toggle sits under Amulet generation in Settings (on by default). The
    atlas still draws only real influences, so a route step through a rift is left
    out of its trail until step 2 gives rifts their own look.

- **A stream-clarity pass: bigger board numbers, one checklist row per KIND of
  body, a tidy toast column, and pixel art that stays pixel art.**
  - **Identical bodies share one checklist row** (`ReportChecklist.group_bodies`).
    Same enemy, same goal, no status riding it → one row with a **×N** chip, on
    the report step and the standing list alike. **One tick answers ONE body**:
    the box is aimed at the group's front-line body first, and the row comes back
    for the next. Bosses, counted goals and any body carrying a status keep a row
    of their own. The OBS overlay groups the same way (a `count` / `cleared` pair
    on the goal row, ×N on the art, "1 of 3 cleared" under it).
  - **The ❤ / ⚔ / ◆ badges are pills sized to the cell** (`stat_badge_font`):
    15–16px on the small boards, 12px at 7x7 (all were 10px), each on an opaque
    rimmed backing so neighbours no longer run together. Enemy status pips 11 → 14px.
  - **Toasts are one fixed-width column in the bottom-left corner**, newest at the
    bottom, at most three standing (a burst retires the oldest early), colour as a
    stripe down the left edge.
  - **The offering's covers are as tall as their art**: a row of landscape
    screenshots no longer reserves a 200px portrait box and three name lines,
    and the height goes back to the checklist under it.
  - **The haul screen names who is still following you**, one face per kind with
    ×N, and how many walked on as the game ended — the left half was empty on a
    lost game, and "Still following 6" never said where the 6 came from.
  - **Pixel art in the pack is crisp at any size**: a multi-cell piece (the Whip)
    and a bag's art are drawn nearest-neighbour when the source is small, and so
    is the enemy portrait on the note modal.
  - **Fixed:** a single potion (or wand, food, weapon) offered on the drop screen
    said "Read it now"; it uses the piece's own verb (`LootSystem.use_verb`).
  - **The Amulet-pressure ladder is a segmented bar**, not ▮/▯ glyphs — the hollow
    one read as a missing-font box on stream.
  - **The haul screen's way out no longer says "(leaving N behind)"**: beside
    "Still following" the N read as enemies. It names where it goes and nothing else.
  - **Both route maps spell out the kind marks** (`RouteLadder.kind_legend`:
    `! Enemies  !! Champion  ? Event  $ Shop`, in their colours).
  - **Route names are no longer cut off.** The kind mark and the ⚔/⛓ badges sit
    in a band along the rung's top and the name takes the full width under it,
    at a size fitted so every word fits whole (`RouteLadder.fit_name_size`,
    13px down to 9px). Rungs are 150x68 with 20px gaps (were 48 + 40), so a layer
    is the same height and every zoom-to-fit is unchanged. A ladder fitted to its
    view's height widens its rungs into the spare width (cfg `room_w`, up to 2x),
    in the game-choice popup and the map window; badges and the 📍/◆ prefix now
    appear by the rung's own size rather than by zoom.
  - **Loot names in the pack and on the haul table** are 11px and, when unknown,
    dim rather than faint; **assembled scroll titles are dealt in capitals** like
    the whole ones ("AH BLOTO FESTR" beside "ZELGO MER").
  - **The relic strip says "no relics yet"** rather than "nothing carried yet",
    which contradicted a Loot bar holding a Whip directly beneath it.

- **Brimstone stuns, Censer reaches two columns, three new Vampire Survivors
  weapons and a Duplicator, a starting loadout, and a lost run can stand a body
  up** (spec §3.2, §4, §8.2; `docs/loot-passives.md` §12-§13).
  - **Brimstone Bombs**: the target still takes the bomb's point, but the rays
    down its row and column now lay **1 Stun** instead of damage — on bosses too —
    out of every row and column a wide target covers. Mines in the rays are no
    longer set off by them; Hot Bombs' fire still covers the whole cross.
  - **Censer** holds the **two** front columns out of every extra turn
    (`front_column_slow 2`; the field is a column count now).
  - **Lightning Ring / Thunder Loop** aim `random`: no click, each strike lands on
    a random enemy. Each swing earns +1 **Replay** (one more strike per swing, up to
    4); the count lives on the pack entry and **carries through the evolution**.
    Thunder Loop's requirement names **Duplicator** directly — evolutions can now
    name one item or trinket instead of a tag.
  - **Duplicator** (trinket): an adjacent weapon fires its whole swing twice.
  - **Whip / Bloody Tear**: Bloody Tear heals 1 per enemy hit, through a new
    `weapon_hit` hook.
  - **Hero Longsword** is `stun 2, push right 1`: the swing's Effect may add
    `push right|left|up|down N`, a free shove after the Stun (`GameLoop2.shove`).
    Weapons gained a `Type` column (Melee / Ranged).
  - **The board shows what a swing hit**: the squares each strike covered stay
    washed in orange (numbered when there were several) until the board next moves
    (`GameLoop2.last_strike`). Brimstone blasts use it too.
  - **Starting loadout** replaces Starting items: a relic or loot by name, or
    `N random [tag] <kind>` — Antonio starts with an (empty) Whip, Erratic Deck
    with a random joker card, Minä with a random wand. Cards gained `Tags`
    (joker / tarot / playing_card). Both character screens print the whole loadout.
  - **A lost run may stand a body up**: 0% on the first, then 25%, 50%, 75%,
    certain, dropping back to 0% after a spawn and at the end of each game. Rolled
    off the game in play's type and tier, after the turn. It is a spawn event like
    every other, so the fourth brings a boss and an outward board growth mid-game;
    a line above the grid warns while the next spawn is that one. The chance is on
    the tracker button.
  - **Sheet:** Dicevaders and its four connections imported; the grammar cells
    for the new pieces filled by `tools/_weapons_lightning_setup.py`.

- **The pack can be sorted mid-game, bags explain themselves, and a dragged
  piece is the size of the slot it is over.**
  - **Rearranging is no longer locked while a game is being reported.** The loot
    window's pack can be dragged and turned (pieces and bags) during the report
    step; only the bin still waits until the game is reported (spec §4.3).
  - **Bags have a hover card** on their tab and on each of their empty cells:
    the bag's name, size, and what it does.
  - **The drag preview follows the pack under the cursor** (`LootGrid.scale_under`):
    over a pack shrunk to fit its bags, the piece or bag in your hand shrinks
    with it. Away from every pack it keeps the size it was picked up at.
  - **The haul screen gives the pack the room it has.** A pack with bags used to
    be held to the 3x3's box and drawn at half size next to a mostly empty left
    column. It may now widen until the left column is down to 320px
    (`PostCombatScreen.LEFT_MIN`), and the table stays two columns wide beside a
    bagged pack so the pack gets that width.
  - **The main menu drops every kind of loot**: trinkets, weapons, bags and
    cards now fall too. Each loot folder gets up to four guaranteed seats in the
    pool, so five bags and six weapons still show on every launch. Cards skip the
    cut-out check, because a card is a rectangle.
  - **Weapons in the debug menu**: a Weapons tab under Grant, with an
    Empty/Full switch (Full by default, so a swing can be tested straight away).

- **Weapons, evolutions, food on charges, a loot row in the shop, and a hover
  glow for neighbours** (`docs/loot-passives.md` §11-§14, spec §14.3).
  - **Weapons** are the eighth loot kind (six, from the new `weapons` sheet). One
    sits in the pack with a footprint, is found **empty**, and charges **+1 per
    game** when its goal — a row under "Any time:" on the report checklist — is
    confirmed, **won or lost**. At 3 it swings: the board lights the squares its
    `Aim` allows, hovering one previews its `Area`, and every enemy covered takes
    its Stun once. Whetstone and the Hero swords sharpen neighbouring weapons,
    Stankus' Toothpick counts the food touching it, King Bomber pays a gold per
    enemy stunned (a new `weapon_stunned` hook and `if_self` gate). Weight 1 of
    19 in the drop. `goals` now writes a sixth owner sheet, `weapons`.
  - **Area words** gained `plus`, `diagonals`, `RxC` rectangles (rows centred,
    columns away from you) and drawn shapes (`.#./#O#/.#.`) in
    `GameLoop2.area_cells`, clipped as before. `3x3`/`5x5` keep their meaning.
  - **Evolutions** (new `evolutions` sheet): Wooden Sword + a whetstone → Hero
    Sword, Hero Sword + two → Hero Longsword, + a garlic → Stankus' Toothpick,
    Lil' Bomber + a crown → King Bomber (the crown is kept). The requirement
    counts wherever it is held, relic or trinket; the weapon's button reads
    Evolve, and the player picks when more than enough are held.
  - **Food counts CHARGES** (`enemy_killed charges=N:`), so everything that
    charges loot reaches it — those cards now say "Chargeable Items and Loot".
    A move beside more food that leaves one already holding enough makes it
    READY (a `+1` chip, a toast): it pays on its next charge. The food rule is
    printed on every food.
  - **Bags:** Fanny Pack (a 10% chance a charge lands twice) and Holdall (a
    Temporary Shield per 2 unidentified pieces in it).
  - **The shop sells three pieces of loot** beside its three relics, rolled as
    drops are, masked while unidentified, one gold under a relic of the same
    rarity; a reroll redraws both rows.
  - **Hovering a pack piece** lights what it works on (green) and what works on
    it (blue).
  - **Sheet:** `cards` and `trinkets` grew a `Type` column (the card generator
    reads it, not a "Passive:" prefix — which is why Barricade stopped
    generating), `scrolls`/`potions`/`wands` a `Tags` column, `weapons` a
    `Passive Effect` column. The missing goal rows, effect cells and two typos
    were filled by `tools/_weapons_food_charges_setup.py`.

- **Staggered is gone: a goal hit the body survives stuns it for 2 turns**
  (§7.2). There was Stun (N turns, one stack each) and Staggered (the rest of the
  game), and they overlapped badly: Stun stacks wore off on turns Staggered had
  already paid for, so stunning a Staggered body wasted the stun. Now a survivor
  gets `GOAL_HIT_STUN` (2) stacks, and stacks just add. Those stacks are **quiet**
  — they hang no Stun bonus row, since a chest reward is for a stun the player
  spent — tracked by a new body key `quiet_stun`, which the turn wears first. A
  game handed in spends no turns, so a stun laid at the report holds the next
  game's first two lost runs, where Staggered held nothing past the report. A
  stunned body waiting off the grid no longer walks on (walking on is a step).
  The grey `STAGGERED` overlay is gone; a stunned body cools toward blue and
  carries the Stun pip, and its card says how many turns came from the goal hit.
  Old saves fold their staggered bodies in as a goal hit's stun.

- **Food: shaped pieces that count enemies defeated** (`docs/loot-passives.md`
  §10-§11). Five Backpack Battles foods join the trinkets: Broccoli and Garlic
  (2x1), Carrot and Cheese (1x2), Cupcake. Their "every X seconds" is **every X
  enemies defeated** (`enemy_killed every=N`), counted on the piece and carried
  across games. Each different food touching a food lowers its N by one, to a
  minimum of 1. `Size` on the `trinkets` and `bags` sheets is read ROWS FIRST, as
  on `enemies` and as the art is painted: Broccoli's 2x1 and the Potion Belt's
  4x1 stand. The count is drawn on the piece ("2/6", green when food is
  helping it). Pieces can now be any rectangle: one piece over several cells,
  inside the 3x3 or one bag, moving and turning only where its shape fits, and
  turning with its bag. New verb `gain_top_buff`. Sheet edited through
  `_trinkets_food_effect_cells.py`.

- **Blueprint copies any loot**, not only passives. Beside a scroll, pill, potion,
  card or wand it has a Use button, is used as that piece, and is spent doing it;
  the piece it copied stays.

- **Random buffs and debuffs move one stack at a time.** `remove_random_debuff`
  used to take a whole status off; `gain_random_buff N` is now N single stacks.

- **Luck is a 50% chance of a reroll per point**, not a guaranteed one. At 1 Luck
  a 25% chance is 34.4%, at 3 Luck 49.8%; the odds quoted on buttons use the exact
  closed form (`Stats.effective_chance`).

- **Bags: the seventh loot kind, and a pack with a shape** (`docs/loot-passives.md`
  §6). Leather Bag (2x2), Potion Belt (4x1) and Protective Purse (1x1) from
  Backpack Battles attach edge to edge to the fixed 3x3 and add their cells to it,
  with no size limit. Drag one onto the pack's edge from the floor or a report's
  table; R or right-click turns it mid-drag; in the loot window it moves by its
  tab (or any empty cell) with its contents inside, and comes off in the bin only
  when empty. `LootGrid` is now a Container that places slots by cell and shrinks
  them to fit. Blueprint's "to the right" reads across into a bag. Protective
  Purse shields each game's start; Potion Belt pays a random buff for the first
  potion spent from it each game and removes a random debuff every fourth — new
  gates `if_loot=`, `if_in_bag`, `every=N` and verbs `gain_random_buff`,
  `remove_random_debuff`. Sheet edited through `_bags_effect_cells.py`.

- **Every piece of loot turns** (`docs/loot-passives.md` §2): R or right-click
  while dragging, or drop it back on its own slot turned. Saved as `rot` on the
  entry and drawn turned; a Blueprint copies the way it faces ("Copies v").

- **Pack cells are squares** (104px), with a one-line name.

- **Loot kinds are weighted** (`GameState.LOOT_WEIGHTS`): scrolls, pills, potions
  and cards 3; wands, trinkets and bags 2 — so the kinds a run keeps are a little
  rarer than the ones it spends.

- **First tuning pass on the loot passives.** Trading Card pays +2 Gold (was +3);
  To the Moon pays +1 per 3 Gold held (was per 5); Isaac's Fork is a 25% chance
  (was 10%). Sheet edited through `_passives_tuning_trading_moon_fork.py`.

- **Every copy ability copies a wand zap** (`docs/loot-passives.md` §9). Echo
  Form, Echo Chamber and Endless Nameless all treat a zap like any other use; the
  charge still comes off exactly once. Echo Chamber remembers where a zap was
  aimed, so a replay off the back of an un-aimed use still lands. Endless
  Nameless's copy of a wand is never empty (at least one charge). Supersedes
  wands-design §4.4.

- **Barricade and Echo Form are passive cards** (`docs/loot-passives.md` §8).
  Barricade banks every game's unspent Temporary Shields into Shields while held;
  Echo Form copies the first piece of loot used in each game (a wand zap does not
  use it up). Both leave a toast when they act, and a Blueprint beside either
  counts twice. The one-game run flags they used to arm are gone;
  `loot_uses_this_game` is new and saved.

- **Loot passives: trinkets, passive cards, and a pack where position matters**
  (`docs/loot-passives.md`).
  - **Trinkets are the sixth loot kind**: eleven Isaac trinkets from the new
    `trinkets` sheet (`generate_trinket2_tres.py` → `data/trinkets2.0/`), a sixth of
    the kind-blind drop. **Five Balatro cards are passive** (Blueprint, Chaos the
    Clown, Rocket, To the Moon, Trading Card). Neither is ever spent: the pack draws
    a "Passive" plate where Use would be.
  - **They reuse the relic machinery.** Their Effect cells are relic grammar,
    compiled by `generate_item_tres.parse_loot_passive`; at runtime `LootPassives`
    hands each working piece to `fire_run_item_triggers` and
    `_recompute_item_bonuses` as a relic-shaped source, so hooks, gates, chance and
    Luck behave identically.
  - **Position matters.** Blueprint copies the piece to its right (rows do not
    wrap, and it chains through other Blueprints). Stat and status grants are
    re-derived from the arrangement on every pack change, so moving a piece moves
    the numbers.
  - **Five new hooks**: `game_won` (a real win, narrower than `game_beaten`),
    `shop_entered`, `boss_spawned`, `loot_used`, `card_binned`; gates `if_boss` and
    `once_per_game`; verbs `charge_random`, `drop_copy`, `bump`, `gain_card`, and
    `gain_gold per=/of=/plus=counter`.
  - **Gold a trigger paid never rolls the pack's pennies**, so coin trinkets cannot
    chain into loops. Relic chains (Lucky Fysh → Dragon Fruit) are unchanged.
  - **Every relic or passive that fires leaves a toast with its picture**, reading
    what it actually changed. Nested triggers report only their own effect, a
    missed chance is silent, and repeats from one source stack (`×N`).
  - **IV - The Emperor** (card) summons a boss of the current type and tier;
    **Deck of Cards** (relic, Charged 2) deals a card. Swallowed Penny's line now
    says "when losing Health", which is what it does.

- **Playtest pass: a Collection popup, crisp pixel art, and a bigger menu.**
  - **Small enemy art is drawn crisp everywhere.** `UITheme.is_small_art` (≤128px
    on its longest side) switches a picture to nearest-neighbour filtering whatever
    box it is drawn in, alongside the old "drawn larger than its pixels" rule. The
    board now measures against the body's whole footprint rather than one cell, and
    the offering's Beatable pips, the haul's reason faces, the Atlas and the
    Collection's enemy rows go through `apply_crisp` like everything else.
  - **The Completion confirm is the header, the rows and the notes.** Titled
    "Completion", no body paragraph, no sub-header; `ConfirmPanel` hides an empty
    body.
  - **A counted goal's `−` is there from the start**, darkened and disabled at 0,
    and the stacked `+`/`−` are half height (`COUNT_BTN_H`) so the row is exactly
    as tall as its neighbours.
  - **The Collection opens an entry in a popup over the grid**, rather than a side
    pane that reflowed the grid on every click. The picked cell is lit (thick rim,
    tinted fill, gold glow), and ◀ ▶ (or the arrow keys) step through the grid in
    layout order. Escape closes the popup first. The Events tab no longer opens an
    entry by itself. The backdrop behind the Collection is dimmed 0.18, not 0.72,
    so the menu's falling art is clear around the (opaque) panel.
  - **Bosses are colour-coded like enemies**: by distance on the board
    (`BattlefieldView.threat_color` ignores `is_boss`; the ☠ disc keeps
    `BOSS_ORANGE`) and by game type in the Collection.
  - **The start picker's enemy wears the board's hover card**
    (`BattlefieldView.offered_enemy_hover`) instead of a stock tooltip.
  - **The main menu is 25% larger**: title, buttons, fonts, the profile row and the
    save list. The two stack gaps shrank a little so the column still fits 720p
    (693px). The falling art grew by about a sixth and its clear band widened to
    0.40 for the wider column.

- **Playtest pass: the escape gate, the board's animations, and a tidier page.**
  A list of notes from a play session. Spec: §3.2, §19.5.
  - **Escape opens after 3 lost runs of the game in play**
    (`GameLoop2.ESCAPE_AFTER_LOST_RUNS`, `Overworld2.can_escape`). The count is
    per landing — every game, a repeat included, starts at zero. Ungated, the
    door was the answer to any game that looked too hard. **After a body went
    down to its goal, escaping costs what handing the game in does** — no +1, no
    floor of two (`GameLoop2.end_of_game_price`). The button is up but dark until
    then, with a countdown under it.
  - **Hovers are compact boxes.** Godot's stock tooltip never wraps, so a
    two-sentence tip ran across the screen. `HoverButton` (a Button whose
    `_make_custom_tooltip` draws `HoverCard.tip`) now backs every button on the
    run's page, the board, the offering, the game card, the haul and the start
    picker: a HoverCard if one is attached, else the plain text wrapped at
    `HoverCard.TEXT_WRAP`. `HoverPanel` / `HoverBox` fall back the same way. The
    Escape button carries a card of its own (`Overworld2.escape_hover`).
  - **Bodies arriving and leaving are animated** (`BattlefieldView._play_arrivals`
    / `_play_departures`). A body the end of a game stood up used to simply be
    there, and with nothing else moving the haul screen came straight down over
    it, so the spawn happened off screen in effect. Newcomers now walk on from
    past the back edge with a landing flash, and a body cleared at the hand-in
    fades where it stood. **Crowds are staggered** (`stagger_step`): several
    strikes, arrivals or departures play one after another inside about a second,
    not all on one frame, and the hero's recoil no longer fights itself.
  - **The strip above the grid is two lines**: the pressure and its ladder with
    the end-of-game price on the right, then the small print (hops, next boss,
    difficulty). The `▦ 4×4` board size is gone from it; the grid shows that.
  - **The boss wears a ☠ on its top-left corner** on the grid, pulled out onto
    the frame so it covers the corner rather than the face.
  - **Enemy status pips are smaller** (16 → 11px) and hang less far below the
    box, so they cover less of the body underneath.
  - **The round checkmarks are anti-aliased on both edges** (`UITheme.check_icon`
    `armed`); the inner edge used to be a hard staircase.
  - **The haul screen's numbers are live**: using loot on it moves the Health
    tile at once (`PostCombatScreen._refresh_tally`).
  - **The start picker shows "+ ?" beside each road's enemy** when a second body
    will be rolled on arrival.
  - **The offering is headed "Choose a Game"**, large and centred, and the idle
    "Hover a game to see…" sentence is gone.
  - **★ Rate moved onto the card a game opens** (`GameChoiceModal._rate_button`),
    scoring the game on that card; it is off the offering's controls row. The
    card's left column is re-laid out: the cover with a left-aligned list of its
    facts beside it (year and genre, connections, shields, record, Rate), the
    source under the pair.

- **Combat redesign: losing moves the board, ending a game fills it.** A pass to
  make the enemy grid less obtuse, taken from a design conversation rather than a
  bug. Spec: §3.2, §7.2–7.4, §8.2, §19.5–19.8.
  - **The extra turns are gone.** Reporting a game near the Amulet used to hand
    every body one or two free actions, which punished finishing a game and meant
    a body's column wasn't its countdown. Now only a **lost run** moves the board,
    one turn each; handing a game in moves nobody. `GameLoop2.enemy_turns`,
    `RunDifficulty.extra_turns_for_hops` / `extra_text` are gone.
  - **Every game that ends stands bodies up** at the back column: the Amulet
    pressure's 0 / 1 / 2 by hops (`RunDifficulty.pressure_for_hops`), +1 when
    nothing was defeated there, +1 always on an escape
    (`GameLoop2.end_of_game_price`). It happens at Event and Shop nodes too. A
    lost run no longer spawns anything, so nothing arrives mid-game, and nor does
    a mid-game tier step or boss. A teleport still skips it (`road_spawns`).
  - **A full back column shoves a lane forward** instead of queueing the newcomer
    (`GameLoop2._shove_plan`): a chain push, the lane that needs the least
    pushing, multi-lane bodies moving as one piece, each step through the Push
    verb's `_move_entry` so mines and fire still bite. Being shoved is not a turn.
    Only a board packed to the front queues.
  - **The difficulty-up is every 4th spawn event** (was 3rd): the tier steps, the
    board grows and a boss walks on, together. End-of-game spawns count toward it.
  - **Escape is always open.** The three gates (a hit, three kills, five losses)
    and their countdown line are gone; the door costs the end-of-game bodies + 1
    and pays no chest, and the line under the button says so.
  - **Censer** now holds the front column out of every *extra* turn — Predatory
    Scent's, and anything added later — rather than taking one off the retired
    road turns (sheet reworded by `tools/_items2_censer_extra_turns_setup.py`).
  - **Follow-ups.** An escape never stands up fewer than 2 bodies
    (`GameLoop2.ESCAPE_MIN_BODIES`). When no lane can be shoved forward, the body
    in the newcomer's way steps one lane sideways into a free cell
    (`_side_shove_plan`). Spawners that never attack are never shoved forward,
    only aside (`_is_anchored`); Immobile bodies and corpses are shoved like
    anything else. Only a goal the player answers waives the
    +1 for nothing defeated (`_defeat`'s `goal_kill`); a goal-hit fired off an
    effect still drops but does not count.
  - **The countdown moved to hover and card.** A body's hover and its info card say
    "strikes after N more lost runs" (`GameLoop2.strike_countdown_text`); the
    board keeps its ⚔ badge and threat colour. The strip reads `☠ AMULET PRESSURE
    N`, `☠ +N when this game ends` and `boss in N spawns`; cards read *Pressure
    rises / eases*. How to Play is rewritten to match.

- **Playtest fixes: spawns, the Champion card, the reward and run-over screens.**
  - **A game handed in with nothing defeated spawns again** (§19.5). `beat_game`
    priced the failure after it had already marked the game over, and
    `failure_price` answers 0 for a game not in play, so every report was free.
    The price is now taken while the game is still in play (after the report's
    own defeats, which still shut the tap) and paid after the resolve, as before.
  - **A Champion card shows the boss that walks on.** It used to advertise an
    ordinary enemy and roll a different body, a boss, at the commit.
    `Overworld2._roll_card_enemy` rolls the boss when the card is drawn.
  - **Spawns enter at the back.** Two causes. A spawn event that crossed a tier
    grew the board AFTER its bodies were placed, which left them one column in
    front of the new back column; the event is now counted before anything is
    placed and its capstone boss lands after. And `spawn_to_stack` (failure
    spawns, the capstone, conjured monsters) dropped a body into the nearest free
    square when the back column was full, which could be the front line. It now
    waits in the off-grid queue like every other spawn (docs/wands-design.md §5.4).
  - **No "Leave it" on the reward screen's chests.** A chest you don't want is
    one you don't take; the screen's way out already leaves everything unclaimed.
    The standalone chest modal keeps the button, since it is its only exit.
  - **The start cards lose `→ Optimal Path`.** `⚙ Details` already draws the same
    route ladder.
  - **The run-over road strip no longer clips the tier badges.** The badge
    overhangs its cover's top-right corner, and the strip's scroll container cut
    it off; the strip is now padded by the overhang.

- **The manual caught up with §19.** A read of How to Play against the spec
  found it still teaching retired rules:
  - the ESCORT, instead of "two bodies walk on";
  - "every game on the map has exactly one enemy";
  - a tier that rose every three games *played*, with every third game a boss;
  - followers that "attack after every game", with a "pressure multiplier";
  - damage "1 to 3" (ordinary enemies are authored 1–4, bosses 3–9);
  - Bash and Transmute "pressed inside a game's card";
  - shields called "tries".

  All corrected. It also now teaches what it never mentioned: the four kind marks,
  an Event node firing on arrival, and a new section on losing with nothing down,
  with its price table read from `RunDifficulty` so it cannot drift.
  `test_how_to_play` pins the new material and asserts the retired phrases stay
  gone.

- **The last 57 gaps are on the spacing scale.** They sat between two steps and
  were snapped by one rule: a value exactly between two steps goes to the
  smaller one, and 18 goes to 16. So a snap could only take height away, which
  kept the 720p page safe. The two gaps above the top step (22 and 26, the
  section breaks on the post-game and run-over screens) got a new
  `GAP_BREAK := 24` rather than being squashed to 16. Every affected screen was
  captured before and after from a seeded run and compared side by side; nothing
  reads worse, and the map's node card now fits without a scrollbar. Every font
  size and every gap in the project is now a named step.

- **Cleanup and speed: the page loads 39% faster, the Events tab opens in 53 ms,
  and the layout and menu leftovers are closed.**

  **The run's page compiled 49 scripts before it could appear**, about 1.4 s
  between Start Run and the page. The backlog blamed something superlinear in
  `Overworld2.gd`. Measured, the file's own compile is ~390 ms. The rest was
  every class it NAMED, most of them screens a run may never open. Those are now
  loaded by path when they open, and three second-hand routes to the 2,800-line
  star chart were cut. It now compiles 33 scripts in ~880 ms, and
  `test_page_load.gd` keeps it that way. One assumption was measured and turned
  out wrong before it shipped: a literal `load()` path is NOT compiled eagerly.
  Only `preload` and a class name are.

  **The Events tab** re-decoded every event picture (up to 1616px, drawn at 80)
  on every rebuild. Pictures now load on a thread once, are shrunk once and are
  cached for the session: 473 → 53 ms to open, ~40 after. The first version of
  the fix froze for 663 ms in one frame, because a single Lanczos pass costs
  571 ms for the sixteen. Halving then bilinear costs 51 ms.

  **`GameLoop2.gd`, measured for the first time:** 157 ms of its own compile, at
  boot. Not a problem, and written down so nobody goes looking.

  **Every gap in the project is on the spacing scale.** 223 literals across 41
  files became `UITheme.GAP_*` names. Each changed line was read back with the
  name swapped for its number and matched byte for byte, so nothing moved.
  `MIGRATED_GAPS` is asserted complete like the fonts'. 57 values that sit
  between two steps are listed per file, because snapping them is a restyle.

  **The main menu** carries its real colours in the scene rather than being
  repainted at `_ready`, pinned to `UITheme` by a test. **Continue** is hidden,
  not greyed out, when there is nothing to continue.

- **A boss can be Scrambled but not Bashed (§7.1, the spec's last open
  decision).** A Champion node refuses a Bash, read off the node's kind so it
  holds whatever game the node plays. It says why on screen, keeps the charge,
  and leaves the armed verb up to be aimed elsewhere, the way the Amulet's refusal
  already worked. Scramble and Transmute are still allowed: a redraw or a
  different game still puts a boss in front of you, where a Bash would remove the
  fight for good. The Bash chip's tooltip and the manual say so.

  The boss's attack value, the other half of the open question, turned out to be
  settled by content: the `bosses` sheet authors it per boss at 3 / 5 / 7 / 9.
  §12 now lists nothing open. It also still listed the OBS overlay and enemy
  abilities, both long since built, and still put the shops at the ten hubs.

  Every Bash test helper now marks its target an Enemies node. About one card in
  ten is a Champion, so a helper that took "the first card that isn't the Amulet"
  would have failed on the deal about one run in ten.

- **The report checklist has a ceiling, so a crowded board no longer pushes the
  page past a 720p window.** Every body standing adds a goal row of ~51px and the
  stack has no upper bound. Measured before the fix, the page went over at four
  bodies (627 of 625px), shop or no shop. The backlog blamed the shop, which
  turned out to make no difference. The checklist now sits in a scroll capped to
  what the left column has left under the window
  (`Overworld2._fit_checklist`, floor of about two rows), so the page stops at
  625 however many bodies stand. ✓ Completed Game and Escape stay on screen under
  it.

  A previous attempt at the same fix took an empty board to 1928px. The
  difference is the scroll's horizontal mode: on AUTO the box is laid out at its
  minimum width and every goal wraps a word a line; DISABLED hands it the panel's
  width. A test asserts that, alongside the fit, and the shop fit test stands
  eight extra bodies rather than clearing the board. Closed in
  [`docs/layout-review-backlog.md`](docs/layout-review-backlog.md).

- **The hubs are retired: a shop is a Shop node, and only a Shop node (§19.7).**
  Shops stood at the run's ten best-connected games until §19 dealt a Shop kind
  onto 10% of the map. For one pass the two rules ran side by side, so a rung
  could carry both a 🛒 and a `$`. Now `ShopSystem.is_shop(node)` reads the node's
  kind and nothing else, and `hub_games`, `is_hub` and `NUM_HUBS` are gone.
  `hub_ids` survives as `RunGraph.best_connected`, a plain degree sort that a test
  and `tools/dump_map_health.gd` still ask for.

  **The shelf is keyed by NODE id now, and that reverses a rule.** The hub rule
  read the game PLAYED at a node: transmute a hub and the off-map game pasted
  over it was never a hub, so the shop left with the game and the spot went back
  to paying an event. With a `$` on the card that would be a badge that stopped
  meaning what it said, which §19.2 exists to prevent. So a transmuted Shop node
  plays a different game, still sells from the same shelf, and still pays no
  event (`EventSystem.roll_for_arrival` asks `is_shop` of the node). The panel is
  still named after the game you actually played there.

  **The Hermit goes to the nearest Shop node**, measured in roads, ties drawn
  between. The op is `teleport_shop` (was `teleport_hub`), and the card reads
  "Teleport to the nearest Shop". The text was changed in the `cards` sheet with
  `_xlsx_surgery.replace_cells` and regenerated, which moved only
  `ix_the_hermit.tres`.

  **What went with them.** The rung's 🛒 cart, which the `$` kind mark now says
  (the map legend reads `$ = a shop`). The manual's "ten best-connected games"
  section, rewritten around Shop nodes. `RouteLadder.played_id`, whose only
  remaining caller was the cart.

  **Saves.** A save from the hub era still loads. Its `hubs` list is ignored, and
  its shelves, keyed by what were hub ids, sit unused. `SAVE_VERSION` did not
  move: nothing in the run is misread, it just stops selling where the hubs
  were.

  **Tests.** The hub-list tests became Shop-node tests. Every shop test now
  STAMPS a node Shop rather than looking for one, so none rides on where the deal
  put them. The page-fit test walked all ten hubs because a long hub NAME once
  overflowed the page. The header is a flat "Shop" now, so it mounts the shop
  underfoot and the longest-named Shop node on the map instead. The "Event node
  on a hub" test can't happen any more (a node has one kind), so it now covers
  the other gate an Event node steps over: a node that has already paid its
  event.

- **§19.8 finished: the strip names what losing costs, and the map shows
  every node's kind.** The first pass put kind marks on the offered cards and the
  popup; this one does the other two surfaces the section lists.

  **The battlefield strip** gains two readouts beside `⏱ EXTRA TURNS N`:
  `☠ +N on a loss` and `boss in N spawns`. The strip already said what handing a
  game in costs; since §19.5 losing one costs something too, and the two numbers
  a player needs before trying once more are the bodies it stands up and whether
  that spawn is the one that lands a boss. When one of §19.5's exemptions applies
  the price reads `☠ none on a loss` and the hover card names WHICH one (a body
  went down, an Event or Shop node, the Amulet), because "none" with no reason
  reads as a bug. The price comes from the new `GameLoop2.failure_price`, which
  `failure_spawn_count` now answers from too, so the strip cannot drift from the
  spawn. The count comes from `RunDifficulty.spawns_to_boss`, and a test walks
  four bands to check it hits 1 exactly when `is_boss_spawn` will fire.

  **The 🗺 map and the route ladder** both draw through `RouteLadder.node_box`,
  so one change covers both: every rung wears its kind mark in the top-left
  corner, and the rung's card lists it as a `Kind` fact in words. The mark shows
  at every zoom, where the other badges drop out on a shrunk rung, because the
  kind is the one thing on a rung that its colour doesn't already show. It reads
  the rung's id rather than the game played there (§19.2), the opposite of the
  🛒 hub badge beside it. That badge stays until §19.7 retires the hubs; until
  then a hub still sells, so a rung can honestly carry both.

  The fourth bullet (log + notification when a failure spawn lands) was already
  in `GameLoop2.spawn_for_failure`; the spec now says so.

- **Node kinds and the spawn model — spec only, no code yet
  ([`docs/games-first-redesign.md`](docs/games-first-redesign.md) §19).** Two
  changes that only work together. A game on the map is now one of four **kinds**
  — Enemies (60%), Event (20%), Champion (10%), Shop (10%) — assigned to every
  graph node **at run start** and frozen there, so a card's badge can never
  become a lie and the 🗺 map and route ladder can show the road ahead by kind.
  All four are still a real video game you go and play; the kind decides what
  stands on the board, not whether you play. The kinds differ in **what happens**
  and not in what you are handed: an Enemies node pays no bonus, because its two
  bodies already pay +1 gold each and a piece of loot on the square they fell in,
  in proportion to how much of the node you actually answered. A flat fee on top
  was also a silent economy change — two gold across 60% of a 6–12 game run is
  another 7–14 against a total purse of 8–15 (§14.1). The run's opening game is always
  Enemies and the Amulet is always Champion (atmosphere, not a gate — §18's rule
  that reaching and beating the Amulet wins regardless of the goal is unchanged).

  And enemies no longer arrive only because you chose to fight them. **Every run
  finished without defeating anything spawns bodies** — each lost run, and each
  game handed in with nothing down, win or miss — at 1 / 2 / 3 read off §7.4's
  existing hop bands. Escapes, the Amulet, and Shop and Event nodes are exempt.
  Defeating a single body shuts the tap for that game.

  Three things worth recording about why it is shaped this way.

  **The failure count reads DISTANCE, not tier.** An earlier draft scaled it with
  the tier — and because failure spawns also raise the tier, losing made the next
  loss bigger: five losses ran to thirteen bodies and a boss. Reading it off hops
  to the Amulet cuts the loop, because losing does not move you. The tier still
  climbs on spawn events, but it no longer sizes anything that spawns; it picks
  heavier bodies and grows the board, which on the crowding axis helps.

  **`defeated_this_game` is the counter and `goals_met_this_game` is the trap.**
  Stepping a counted goal up by one is not a defeat (§7.7), and *finishing* one
  is not always a defeat either — a goal deals one hit, and a body with more
  Health survives it Staggered (§7.2). Only `GameLoop2._defeat` increments.

  **Start selection now rejects single-route maps.** A start is offered only if
  its whole shortest-path DAG carries one Event, one Shop, one Champion *that is
  not the Amulet*, `hops − 1` Enemies and more than one route — a floor of
  `hops + 3` nodes, plus one of slack at `hops + 4` so a guaranteed route is not
  entirely pinned. The "not the Amulet" clause matters: the Amulet is always a
  Champion and always the DAG's terminal node, so a plain "one Champion" would
  have been satisfied by the destination and guaranteed nothing about the road.

  Measured over 120 sampled runs (240 start options) beforehand: **15.0% of
  offered start options were a single linear route**, and the floors reject
  15.0% / 21.2% / 27.1% of options at `hops + 2 / 3 / 4`. The number that matters
  is not that one, though — a rejected option is re-drawn against the same
  Amulet, and only when *both* of a run's two starts fail does the Amulet change:
  **1.7% / 3.3% / 5.0% of runs**, against `RunGraph.AMULET_ATTEMPTS`'s eight
  tries.

  **Every in-component game can be the Amulet** (§19.9). The narrowing was never
  the new budget — it was the two steps before it, and both go. The three random
  reference starts (`AMULET_REFERENCE_STARTS`) were a lottery whose problem is
  the floor rather than the average: candidates per run averaged 642 of 790
  (81%), but one draw in forty left **407 — barely half the map** — and because
  which half moves every run, a game was not reliably excluded so much as
  unreliably included. Reading every eligible start makes it deterministic, and
  as shipped it is **790 of 790** — the whole main component, every run, rather
  than the 789 predicted at the old 4–7 band. `AMULET_SCORE_SLACK` goes too,
  having become nearly a no-op in that world: against every reference it cuts
  **one game out of 790**, and none in the owned catalogue.

  **The cost was the open question, and it came back below zero.** A generation
  measured 269 ms with three references, 605 ms reading all of them naively, and
  **270 ms as shipped**. Back to back on the same machine the full suite went
  **768.3s → 658.0s** — the new shape is ~14% FASTER, with five more tests in it,
  because the branching sweeps it retires cost more than the extra references it
  reads. (The first comparison drawn here was against a 461.9s figure recorded on
  a quieter box, which read as a large regression and is not one. Suite wall time
  on this machine is not comparable across sessions; measure both sides in the
  same one.) Two things pay for it, and the first is the one the spec
  predicted: dropping the slack removes the only reason to compute branching
  scores at all, so a reference now costs one memoized BFS and a walk of its
  result rather than that plus a whole-catalogue `dag_branch_scores_from` sweep.
  The second is an early exit, and it is **not a sample** — the loop stops once
  every game that *could* be a candidate is one, past which no remaining start
  can change the answer, so it is the same set rather than an approximation of
  it. On the shipping catalogue that arrives after 27 of the 419 eligible starts,
  because a hub sees most of the map at 4–8 hops by itself; on a catalogue with a
  game no start reaches in band, the exit never fires and the sweep runs to the
  end.

  The sweep is split out as `RunGraph.amulet_candidates_from` so the property can
  be asserted against the live graph rather than inferred from sampled runs —
  which is the only way to tell a stable pool from a lucky one. The new
  `test_amulet_pool.gd` pins full coverage, order-independence, that one
  reference really does see less than all of them, and the trap this rewrite had
  to step around: the old code excluded its three references from candidacy,
  which is harmless at three sticks and, at all of them, would have taken **the
  entire start pool** out of the amulet draw.

  **No Champion is guaranteed on the road** — only the Amulet, which is one.
  An earlier draft required a non-Amulet Champion on every guaranteed route; it
  is dropped rather than fixed, since a 10% roll puts them about anyway and every
  node the guarantee claims is a node the ordinary distribution cannot speak for.
  That drops the budget to `hops + 2`, so at the `hops + 5` floor each guaranteed
  route now carries three spare nodes rather than two. No measurement changes —
  they are all slack-based.

  **Kinds are laid down in a stated order**: pick the Amulet and starts as today
  and stamp them Champion / Enemies; place each route's required kinds on random
  nodes excluding those two; roll the remainder at 60/20/10/10. A node shared
  between routes usually *helps* — three cards over one Amulet means three DAGs
  that converge, so an Event placed for one route satisfies every other route
  containing it. Check before placing; a route that genuinely cannot be satisfied
  sends its start back to be re-picked. The guaranteed placements COUNT against
  the distribution rather than sitting on top, so the odds stay true of the map
  and the guarantee is visibly paid for.

  **Bash can break the guarantee, and that is allowed** — §19.3 describes the map
  the run was dealt, not one the player has since edited. Refusing the Bash would
  be a verb saying no for a reason the card cannot show; re-laying the kinds would
  make a badge change under the player. Noted alongside a pre-existing wrinkle
  §19 makes load-bearing: `shortest_path_dag` is built from `neighbors()`, which
  does not filter bashed games, so a bashed node still draws on the route ladder
  while being unreachable.

  **A Champion node that is also the third spawn event lands two bosses.** The
  rules compose rather than absorbing each other — "on top of whatever else was
  spawning" is meant literally, and a rule that quietly cancelled itself on the
  one node where it would hurt most would be the rule not meaning what it says.

  **`SAVE_VERSION` goes to 3 and version-2 runs cannot be continued**, the way
  version 1 was retired at the 2.0 cut. A run already under way has no node kinds
  and no `spawn_events`, and kinds cannot be derived after the fact — they are
  frozen at run start, so any value invented at load is a badge appearing on a
  map the player was already walking. Retiring the run keeps that rule literally
  true rather than true-except-once. The save file survives; only the in-flight
  run inside it does not.

  **A custom run is held to the same rule and may be refused.** `RunConfig` lets
  a run name its Amulet outright, and `pick_amulet_and_starts` carries a carve-out
  for it — "a named target that no reference can reach is still the run the player
  asked for". That carve-out goes: a named Amulet that cannot field three genres
  is refused at the setup screen with the reason, rather than quietly handing over
  a run whose road is worse than the rules promise. The guarantee is measured
  against the band the run will actually use (`RunConfig.path_band()` when set,
  the default 4–8 otherwise) — testing it against a band the run will not run at
  would make it mean nothing. Note the custom defaults are 5–8, already not the
  standard pair.

  **The Event and the Shop land at opposite ends of the game**, which §19.1's
  table now says rather than implying they both fire on arrival. An event is a
  decision and is worth more before an evening is committed to the game under it;
  a shop is a purchase, and the gold for one is what the game just played pays
  out — open the shelf on arrival and the player shops broke, on a run earning
  8–15 gold in total. The shop keeps §14.4's existing timing exactly.

  **The tier can now step mid-game, and the board grows with it.** A failure
  spawn is a spawn event and happens on a lost run, so the counter can cross a
  tier boundary with a game in play — something `games_played` never could.
  `sync_grid_bounds` runs at the spawn rather than waiting for the report, since
  the tier is what sized that spawn's arrivals and holding the old grid would
  crowd them onto a board the rule says has already grown. Board resizing has
  only ever happened between games; this is the first thing to move it mid-game.

  **The band is absolute**: three cards, all inside 4–8, or the Amulet is not
  used. `pick_amulet_and_starts` today fills a genre-short panel with the best
  reachable start of that genre at ANY distance (the `in_window: false` path),
  and that path is retired — an Amulet that would need it is dropped instead. It
  has no reach limit, so it quietly undoes the run-length ceiling: measured, it
  would have offered Serpentcoil Island a start at 10 or 11 hops, a twelve-game
  evening against a stated ceiling of nine. A control that stops applying exactly
  when it is doing the most work is not a control. A short panel therefore never
  happens — any Amulet reaching the panel already has its three genres.

  **All four owned exclusions are the band's price, not a map defect.** Measured
  at every distance rather than only inside the band, each has the genre it is
  missing, clearing the floor comfortably, just outside 4–8: Dice & Fold slack 10
  at 3 hops, Ember Knights 9 at 3, Everything is Crab 9 at 3, and Serpentcoil
  Island Action 21 at 11h / Deckbuilder 17 at 10h / Strategy 15 at 11h. Three are
  rescued by one hop under the floor, Serpentcoil by two or three over the
  ceiling. Both are refused, and the refusal is the point — a 3-hop card is a
  four-game run and an 11-hop card a twelve-game one. Recorded so nobody
  reintroduces a distance relaxation to "fix" them.

  **There is no fallback — and there were three of them, not one.** The visible
  one filled a genre-short panel with the best reachable start of that genre at
  *any* distance (the `in_window: false` card); behind it sat a band-widening
  fallback for when nothing sat inside the window at all, and behind that a
  sparse-graph fallback offering any reachable game that was not the Amulet, one
  per genre, window ignored. They were ordered widest-last, so the one that did
  the most damage was reached exactly when the map was least able to absorb it —
  measured, the first alone would have offered Serpentcoil Island a start at 10
  or 11 hops, a twelve-game evening on a rule set whose stated ceiling is nine.
  All three are replaced by one line: an Amulet that cannot supply the panel is
  not used, and when none can, `pick_amulet_and_starts` returns `{}` and the
  caller opens an ordinary offering. A run without a start panel is a smaller
  loss than a run whose panel lies about the rules.

  `in_window` stays in the option record as a constant `true`, and `_spread_key`
  keeps an in-window rank that can no longer break a tie. Both are what state
  that the band held; a reader who stops finding them will assume nobody checked
  rather than that nobody had to.

  **A custom run is refused at the setup screen rather than degraded.**
  `pick_amulet_and_starts` carried a carve-out taking a named target directly and
  routing to it at any distance; with it gone, such a target would open on no
  panel at all. `RunGraph.panel_genres(id)` is the new question and
  `CustomRunScreen` asks it as a *problem* — Begin disabled, with the reason and
  the target's name. Two details are load-bearing: it reads the live graph, so
  the screen applies the pending configuration, asks, and restores (a test
  asserts the verdict leaves `RunConfig` exactly as it found it), and the start
  pool comes from `RunGraph.eligible_starts_from`, the same function the
  generator uses — a refusal computed off a different pool than the run uses is a
  refusal about nothing. The answer is cached on the whole configuration it
  depends on, because the verdict re-runs on every keystroke in the target search
  and costs a graph rebuild on each side.

  **AND IT SURFACED A LAYOUT PROBLEM THAT IS NOT MINE TO CLOSE HERE.** With a
  hub's shop mounted, the page measures 614px of the 625 a 720p window leaves —
  and each body standing adds a checklist row at ~41px. The page therefore fits
  ZERO followers with a shop on it. That is not caused by failure spawns; it was
  survivable only while a missed goal was the one way to accumulate bodies and
  the test happened to run on an empty board. It is written up with its
  measurements as an open item in
  [`docs/layout-review-backlog.md`](docs/layout-review-backlog.md), including the
  attempt that made it worse: wrapping the checklist in a `ScrollContainer` sized
  to `min(content, cap)` took an EMPTY board's page to 1928px, because inside a
  scroll the box loses its width constraint and its combined minimum is computed
  against unwrapped text. Nothing is clipped — the page is already in a scroll —
  so this is a fit rule rather than a breakage. Meanwhile
  `test_the_page_still_fits_the_window_with_a_shop_on_it` clears the board first,
  so it measures the shop panel's own contribution as it was written to rather
  than silently becoming a test about the checklist.

  **AN EVENT NODE ON A HUB WAS DELIVERING SILENCE**, and that is the badge
  telling a lie — which is the one thing §19.2 exists to prevent. `roll_for_arrival`
  refuses at a node that already paid an event and at any of the ten hubs
  (§14.4), both right for "does this arrival happen to owe one" and wrong for a
  card that PROMISED one. The hub gate is the one that bit: it depended on
  whether the offering happened to deal a hub, so it failed about one full run in
  three and passed in isolation every time. An Event node now asks
  `EventSystem.roll_for_node`, which steps over both gates and, when nothing is
  eligible, re-shows an event the run has already had rather than relaxing
  anything — relaxing the placement gate would do nothing (no shipping event is
  placed at all), and relaxing the stat requirements produces an event whose
  interesting choices are all greyed out, which is worse than a repeat.

  It took three full runs to find, because two of my own new tests alternated
  which one failed. The thing that found it was making the assertion print all
  four refusal conditions rather than a bare null: `rollable=false` named it in
  one line after two wrong guesses.

  **KIND MARKS ON EVERY SURFACE THAT DRAWS A NODE** (§19.8, first pass): `!`
  Enemies, `!!` Champion, `?` Event, `$` Shop. One or two ASCII characters rather
  than an icon, because they sit on a badge row with 21px of its 160 left and
  they have to read in a COLUMN — three cards side by side put their marks in a
  row, and "? ! $" says what the table is offering before a cover has been
  looked at. ASCII also avoids a `build_glyph_font.py` rebuild.
  `RunGraph.kind_mark` / `kind_tip` hold the text, `UITheme.kind_color` the
  colour (RunGraph is the pure graph layer and must not reach into the theme),
  and `GameChoiceModal` spells the mark out in a sentence — the popup is what a
  player opens to find out what a card MEANS, so it is the one surface that can
  afford one.

  **TWO ENEMY OBJECTS CAN SHARE ONE ID, and two intermittents were hiding
  behind it.** A body's `enemy` is normally Data's own shared resource, which
  made `==` look safe. It is not: `_plain_goals` (inside `_disarm_board`) hands a
  body a `duplicate()` to strip a goal's `ticked` and `count`, which it must do
  for the 21 of 111 bodies authored as `game beaten` or counted. So an identity
  check against such a body is false for an enemy that IS that enemy.

  That was `test_escaping_advances_the_run_and_the_enemy_follows`, failing about
  one run in five. It also reaches the product: `_pick_by_type_tier`'s `exclude`
  and both `fresh == old` guards compared by object — and those are the checks
  whose stated purpose is *"a die that can hand back the exact goal you spent a
  charge escaping is a die the player will stop pressing"*. Identity holds in
  every shipping path today, so this was not a live bug; it would have failed
  silently the first time one of them stopped serving Data's own object. All
  three compare ids now, which is what "the same enemy" meant.

  **AND THE OTHER INTERMITTENT IS SOLVED** —
  `test_the_checklist_follows_a_reroll_of_the_board`, which outlived three
  attempts and two confident wrong hypotheses (a mid-test tier crossing, a
  board-bounds leak), both ruled out by probing the board rather than by
  argument. `reroll_enemies` rolls each body independently, so **two bodies can
  swap enemies with each other**: a real re-roll, two swaps reported, and the
  board carrying the pair it started with. The checklist GROUPS by when a goal
  settles rather than listing the stack in order, so the same two goals in the
  other order render byte for byte the same. Caught by making the assertion print
  the swap count and the names: `2 swapped; ["Monkey", "Floating Eye"] ->
  ["Floating Eye", "Monkey"]`. The test stands ONE body now, where the exclusion
  guarantees a different enemy. Twelve runs, no failures.

  The lesson worth keeping is the diagnostic rather than the fix: three full runs
  were spent guessing because the assertion printed two identical blocks of text
  and nothing else.

  **THE ESCORT IS RETIRED** (§19.4, §19.7) — the number survives, the
  relationship does not. An escort was a *companion*: a body attached to the
  game's own enemy, rolled because that enemy had arrived. An Enemies node stands
  TWO BODIES, and neither is attached to the other — both walk on at the back
  column, both carry their own goal, both are ordinary followers from the moment
  they land, and beating the game answers for neither of them on its own.

  `roll_escort` → `roll_second_body`, `_spawn_escort` → `_spawn_second_body`,
  `escort_instance` / `escort_enemy` → `second_body_instance` / `second_body`,
  and `choose_game`'s flag is `with_second_body`. The card's *"One more enemy
  spawns with it"* is now *"Two bodies walk on"*, or *"A boss of this tier walks
  on, alone"* on a Champion — because the count is a property of the node's KIND
  now rather than of whichever enemy happened to be advertised. `bodies_expected`
  returns 2 / 1 / 0, and **−1 for "nothing to say"** — a stay-or-return card or a
  free game, which is a different fact from a node that genuinely stands nothing
  up and is worth printing.

  The one thing still called an escort in `GameLoop2` is the authored **Escort
  ability** (a Gatekeeper's opening skeletons), which is unrelated and now
  annotated as such — the collision was invisible while the other escort existed.

  **AND THE KIND WAS BEING READ OFF THE WRONG THING.** `_commit_board_for_kind`
  asked `GameState.node_kind(game.id)`, but §19.2 says the kind rides the SLOT:
  that is exactly what makes a transmuted card play a different game at the same
  kind. Reading the game would let a Transmute change what a node does, which is
  a badge moving under the player — the one thing §19.2 exists to prevent — and
  it already disagreed with the report path, which has read the slot since the
  Shop node landed. Fixed via `_committed_kind`.

  That fix caught the test helpers immediately: `_pick_enemies` and `_pick_as`
  forced the kind onto the game id, which is invisible for an ordinary card and
  silently wrong for the transmute test, where the two differ. Both now key on
  the slot, in all seven files.

  **EVERY THIRD SPAWN EVENT PUTS A BOSS ON THE BOARD** (§19.6), on top of
  whatever else was spawning — replacing `RunDifficulty.is_boss_game`'s
  every-third-GAME capstone, which rode the offering as a card's own enemy.
  `is_boss_spawn` counts the same band width; what it counts changed, and three
  things follow.

  A node that lands nothing — an Event or a Shop — no longer brings the capstone
  a step closer, so bosses arrive because the run has been fighting. **A failure
  spawn can be the third one**, so a boss walks on mid-game off a lost run: it
  takes no bomb damage and leaves only by its goal (§7.1), which makes it the
  sharpest thing in §19 and aims it squarely at the player who keeps losing
  without ever clearing a body. And **a Champion node can be the third one too,
  for two bosses** — the rules compose rather than absorbing each other, because
  a rule that quietly cancelled itself on the one node where it would hurt most
  would be the rule not meaning what it says.

  The capstone is deliberately NOT a spawn event of its own. It belongs to the
  event that triggered it; counting it would make every third event count double
  and the ladder run away from the rule describing it.

  **`_boss_round` is retired**, and with it the boss card. The offering deals no
  bosses, so `_slot_enemy_key` stops carrying the flag, the teleport path stops
  re-deciding it, and the saved view-state key is read for old saves and no
  longer written. The warning survives, repointed: `_boss_due_next` asks whether
  the NEXT spawn closes the band — one step ahead of the counter rather than one
  behind it — and is keyed on `spawn_events`, so a bash, transmute or scramble
  redrawing the offering cannot re-announce the same band. It shows no portraits
  now, which is honest: the capstone is rolled when it lands, so there is no
  named body to show in advance.

  **The test rewrite is most of this change.** Six tests were about a mechanism
  that no longer exists, and were re-pointed rather than deleted: the bash and
  transmute pair now assert that neither dodges the capstone (which is true by
  construction, since it rides the spawn), the portrait test takes its boss from
  a Champion node, and the warning tests roll their own boss to inspect. A new
  `_quiet_ladder` helper parks the counter for the tests that COUNT BODIES — the
  third spawn of a run lands a capstone on top of them, so without it the count
  depends on how many games the test happened to play first, which reads as a
  flake and is not one.

  **AND THE ENEMIES YOU GET FOR NOT FIGHTING** (§19.5). Every failure at a game
  where nothing has been defeated spawns bodies — on a lost run, landing with the
  tick, and at a game handed in with nothing down whether the goal was met or
  missed. This is the other half of the node kinds rather than a punishment
  bolted on beside them: without it, the three non-Enemies kinds would simply be
  a way to play a whole run on an empty board.

  Four things buy it off. **Defeating anything** shuts the tap for the rest of
  the game — one body down is the player answering the board, and the rule is
  about a player who never does. **An escape** owes nothing, since they walked
  away and already paid §3.2's price. **The Amulet** owes nothing, since there is
  no next game for anything to walk into. And **an Event or a Shop node** owes
  nothing, since nothing spawned there — those two kinds are genuine breathing
  room and this would take it back.

  `defeated_this_game` is the counter and the distinction it draws is
  load-bearing: it moves in `_defeat` and nowhere else, so stepping a counted
  goal up by one (§7.7) is not progress here, and nor is meeting a goal against a
  body with more Health than the single hit it deals — that leaves it Staggered,
  answered but not down. `goals_met_this_game` is the tempting field and it ticks
  for both.

  **The count is the turn ladder's other column**, written as
  `extra_turns_for_hops(hops) + 1` rather than as a second table so a widened
  band moves both together: 1 in the wilds, 2 closing, 3 on the doorstep. Reading
  it off HOPS rather than the tier is what keeps a losing run survivable — failure
  spawns raise the tier, so a tier-scaled price would make each loss bigger than
  the last, and the draft that did it ran five losses to thirteen bodies. Losing
  does not move you, so the price at a given game is flat. It also gives the run
  a shape: both pressures converge on the doorstep, and routing AWAY from the
  Amulet lowers your failure price, so "back off, clear the stack, come back" is
  a real plan rather than a slower way to lose.

  The bodies roll from the game in play's own type, so a body that turns up
  because you keep losing at a Deckbuilder is a Deckbuilder body. **They never
  join `arrivals`**, which is what stops a Scramble scrubbing them off — that
  would make the failure price refundable for a D6 charge. The undo needs nothing
  new: at a lost run the spawn happens after `log_attempt` has taken its
  snapshot. At a report they land after the resolve, so they do not take the
  turns that report was paying for.

  **Two tests met the new rule head-on and were arranged rather than loosened.**
  `test_the_checklist_does_not_rebuild_when_the_board_only_moves` lost a run and
  got new rows, correctly — its premise is a board that only MOVED, so it now
  puts one body down first and buys the tap off.
  `test_escaping_advances_the_run_and_the_enemy_follows` asserted `stack_size()
  == 1` after an escape; the escape owes nothing, but the lost runs that opened
  the escape gate do, so it asks the question it actually meant — is the
  goal-enemy among the bodies that followed you out.

  **DIFFICULTY IS A CONSEQUENCE NOW, NOT A CLOCK** (§19.6). `GameState.spawn_events`
  counts one per node arrival that landed bodies and one per failure spawn —
  regardless of how many bodies each put down — and `RunDifficulty.current_tier`
  reads that instead of `games_played`. An Event or a Shop node lands nothing and
  ticks nothing, so a player who routes through them and clears goals promptly
  keeps a small board and a low tier for far longer than the old count allowed,
  while one who fights everything climbs faster than it ever did. The ladder used
  to be something the player rode; it is something they steer, in both directions.

  `games_played` is not vestigial and keeps ticking on all four kinds:
  `RunOverScreen` and the OBS overlay report it, `EventSystem` gates requirements
  on `"games"`, and `SaveSystem` derives the autosave seed from it.

  **A Scramble does not tick it**, and the exemption is the point. Scramble comes
  through `choose_game` too — it supersedes what arrived, with a new instance — so
  without an `is_arrival` flag it would be a way to buy your way INTO a fight: a
  charge spent, the same bodies standing there, and the tier a third of a step
  higher. §19.2 says a Scramble is not a way to buy your way out of one; this is
  the same sentence read from the other side.

  **THE TIER CAN STEP MID-RUN, AND THE BOARD GROWS AT THE SPAWN.** `games_played`
  could only cross a band at a report; a spawn event crosses it at the arrival.
  `GameLoop2.note_spawn_event` calls `sync_grid_bounds` there rather than waiting,
  because the tier is what SIZED that spawn's arrivals — holding the board at its
  old size until the report would crowd new bodies onto a grid the rule says has
  already grown, which is the one state §7.3's off-grid queue exists to avoid
  rather than to absorb. The announcement follows the growth to the arrival.

  **Two tests were only usually true and my change moved the dice under them.**
  Both are recorded because the diagnosis mattered more than the fix.
  `test_the_board_plays_then_the_haul_and_the_offering_waits_for_both` asserts the
  resolve plays back — but a playback is one beat per TURN, and a report beyond 5
  hops from the Amulet buys the board no turns at all (§7.4), so out in the wilds
  there is nothing to play and the haul drops straight away. It was really
  asserting that the random graph happened to open the run near its goal, and it
  held only until something perturbed which cards the offering deals. It now
  stands the run inside the band first, via a new `_stand_near_the_amulet` that
  moves the GOAL rather than the player — the cheap half, since where the run
  stands is UI state with a board and an offering hanging off it.
  `test_every_third_encounter_is_a_boss_at_its_own_tier` now sets both counters,
  because its two halves read different ones until §19.7 retires `is_boss_game`.

  I was wrong about the first one twice before getting it right — a tier crossing
  landing mid-test, then a board-bounds leak — and both were ruled out by probing
  the actual board state rather than by argument. The bodies sitting at "col 4 on
  a 4-column board" that looked like the smoking gun were the back column: the
  grid is 1-based, melee at 1.

  **THE KIND NOW DECIDES WHAT STANDS ON THE BOARD** (§19.1). Committing a game
  goes through `Overworld2._commit_board_for_kind`: an Enemies node stands two
  bodies as before, a Champion stands one boss and nothing beside it,
  and an Event or a Shop stands none at all. `GameLoop2.choose_game` takes a
  `with_escort` flag for the Champion's half, defaulting true because Scramble,
  the dev panel and the tests all commit a game without a node in hand.

  The empty board is `GameLoop2.begin_bodiless_game`, deliberately NOT
  `choose_game(null)`: that means "nothing is in play" and drops `game_in_play`,
  which is the state the screen is in *between* games. An Event node is a game
  you go away and play like any other — shields, `games_played`, the ✓ Completed
  Game gate and the game's own loot are identical on all four kinds, and a test
  asserts that of every one of them. What it does not do is put a body up.

  **The Event and the Shop land at opposite ends of the game**, which is the
  whole reason they are two kinds rather than one. The Event fires on ARRIVAL,
  through the existing `open_event` path, because a decision is worth more before
  you have committed an evening to the game it sits on; the Shop queues on
  `_pending_shop` and opens AFTER, because the gold to spend is what the game you
  just played pays out. The Shop half reads the kind off the SLOT rather than the
  game — the kind rides the node, so a transmuted card shops at the same node —
  where the hub rule beside it reads the game, since a hub's shop belongs to that
  storefront. Both stand until §19.7 retires the hub one.

  **233 test call sites became a 60/20/10/10 lottery, and were arranged rather
  than hoped for.** Every `pick()` in the suite used to stand two bodies; now
  what it stands depends on the node. A test that picks and then counts bodies
  would have failed about two runs in five — the exact shape CLAUDE.md warns
  about. So `_pick_enemies` forces the kind on the one node about to be picked
  and leaves the rest of the map as the run dealt it, and it is applied across
  seven files. The tests that are ABOUT kinds call `pick` directly; one of them,
  `test_the_kinds_do_not_move_while_the_run_is_walked`, caught the helper being
  used where it must not be, which is the guard working as intended.

  **A panel test was measuring the wrong thing, and three cards exposed it.**
  `test_the_starts_are_different_distances_when_the_graph_allows_it` required
  every card at a distinct distance whenever two or more distances existed
  *anywhere* against the Amulet. The spread takes ONE CARD PER GENRE, so a
  distance no start of the right genre sits at is a distance the panel cannot
  use — §19.3.2's own table counts 33 owned Amulets fielding three genres at only
  two distances — and the old count ignored the route floor as well. It now
  compares the panel against a maximum matching of genres to distances,
  brute-forced over at most four genres: the same objective `_spread_across_band`
  maximises, stated independently rather than by calling it. With two cards the
  old assertion was almost always true, which is why it survived until the third.

  **One failure in this batch is unexplained rather than fixed.**
  `test_the_checklist_follows_a_reroll_of_the_board` failed once in a full run
  and has not reproduced since — not alone (539/539 twice) and not in the full
  suite after. Two hypotheses were ruled out by measurement rather than argument:
  the play panel's repaint signature does include each body's `display_name`, and
  a sweep of all 13 (type, tier) re-roll buckets found no two enemies that would
  render an identical row, so "re-rolled into something that reads the same" is
  out. The assertion now carries the swap count and the before/after body names,
  so the next occurrence says what happened instead of printing two identical
  blocks of text. Do not assume it was the amulet change: that touches which
  games the run offers, not the checklist.

  **`SAVE_VERSION` goes to 3 and version-2 runs retire** (§19.7), gated by a
  named `MIN_RESUMABLE_VERSION` rather than the bare `>= 2` in two places. A
  version-2 run has no node kinds, and §19.2 freezes those at run start, so any
  value invented at load is a badge appearing on a map the player was already
  walking. The save FILE is untouched — only the in-flight run inside it — the
  way version 1 was retired at the 2.0 cut, and a test asserts both halves.

  An Amulet that cannot supply the panel stays an ordinary node to route through
  and fight at. An
  earlier draft had it fall back to the best route available; the decision is to
  keep the guarantee absolute for now, on the grounds that a rule with an escape
  hatch is a rule nobody can read off the screen. It costs 2 games in the full
  catalogue (Serpentcoil Island, Touhou Genso Wanderer: Lotus Labyrinth R) and 4
  in the owned one (Serpentcoil Island, Dice & Fold, Ember Knights, Everything is
  Crab).

  **The two catalogues exclude for entirely different reasons**, which matters
  before anyone "fixes" it in the sheet. The full catalogue's two are leaves —
  degree 1, every route through one neighbour. The owned catalogue's other three
  are **one node short on one genre**: Dice & Fold, Ember Knights and Everything
  is Crab each have eligible starts in all four genres, clear Action and
  Traditional with slack 9-28, and then come up slack 4 against a floor of 5 on
  Strategy. They are exactly the three Amulets the floor's last rung costs
  (455 → 452), named — at `hops + 4` all three qualify, and Darkest Dungeon sits
  in the same neighbourhood with the same shape and passes on slack 6 rather
  than 4.

  The hub effect is real but second: all three neighbour Slay the Spire (degree
  91) and each has exactly ONE eligible Deckbuilder start in the whole band, at
  slack 1-3, because the deckbuilders cluster within 1-2 hops — inside the 4-hop
  floor. That is why there is no fourth genre to fall back on, not why Strategy
  came up short. So a leaf needs an edge reaching outward; a one-node-short game
  needs no edge at all, just the floor at 4 or one more Strategy game 4-8 hops
  out.

  **A start needs two connections, and both must lead on** (§19.3.1); the route
  floor becomes **`hops + 5`**; and the panel goes to **three cards over a 4–8
  band** (§19.3.2). `MIN_START_CONNECTIONS` drops 3 → 2, with the condition that
  a degree-2 game may open a run only if both its neighbours are themselves
  onward — measured free, since the degree-2 games whose neighbour is a dead end
  contribute no Amulet coverage the rest of the pool doesn't already provide.
  Start pool 246 → 419 full, 124 → 207 owned.

  The loosening and the floor look opposed and are not: more eligible starts
  means more chances one has a genuinely wide route, so the stricter floor stops
  biting. On the owned catalogue, moving `hops + 4` → `hops + 5` costs **24**
  Amulets at `degree ≥ 3` and **3** at `degree ≥ 2` onward. `hops + 7` is the
  cliff (375) and the floor sits two rungs clear of it, because the catalogue
  grows and these numbers move under the rule.

  **The degree-2 pool fixes Darkest Dungeon on its own**, which corrects an
  earlier finding in this entry's own working. At `degree ≥ 3` it was one of two
  owned games that could not field three genres — a hub whose deckbuilder
  neighbours all sit *inside* the 4-hop floor, so no wider band could reach them,
  and the answer looked like buying a game. With degree-2 starts admitted it
  reads Action 11, Traditional 7, Strategy 6: three genres clear outright. The
  fix was a bigger start pool, not a wider band or a purchase.

  **The third card and the wider band pay for each other.** Three cards want
  three distinct *distances* as well as genres (`_spread_across_band`), and a
  four-rung band leaves that preference no room. 4–8 buys +11 full and +12 owned
  Amulets whose panel can offer three genuinely different run lengths — the soft
  column, not the hard one, since three genres was already near-universal. It
  also raises the longest possible run from seven games to eight, each one a real
  roguelike, so it is a pacing change as much as a graph one.

  The two-card opening is accepted rather than solved: `BASE_OFFER_COUNT` is 3
  and the offering draws from the node's neighbours, so a degree-2 start opens
  one card short. The onward condition fixes the quality of those two cards, not
  their number — topping up from two hops out would put a card on the table that
  taking it cannot reach in one move.

  One correction recorded in §19.3: **a fixed slack offset is not a fixed
  branchiness.** The spares spread over however many middle layers a route has,
  so at `hops + 5` a 4-hop route offers ~2.3 ways on per step and an 8-hop route
  ~1.6. An earlier draft claimed the offset scaled so both read alike; it is the
  reverse, and long routes are the thin ones.

  **The budget costs no game its place on the map.** Checked exhaustively —
  every in-component game against every other as a (start, amulet) pair, at both
  game filters. Not one startable game is lost: the pool is 246 (full) / 124
  (owned) with or without the budget, limited by the `degree >= 3` floor that
  was always there. The only loss is three Amulets in the full catalogue and two
  in the owned one, sitting in thin corners where no qualifying start has a
  branching approach; confirmed as the budget's doing by re-running at slack 1,
  where every in-component game can be the Amulet. The games that genuinely
  cannot appear in a run are the 92 (full) / 74 (owned) pruned off-map by
  `_prune_to_main_component`, which is unchanged and long-standing — note the
  owned catalogue loses proportionally more of them, 13.9% against 10.4%, since
  filtering the map removes edges as well as nodes and so fragments it rather
  than merely shrinking it.

  **The budget implies the split, not the other way round**, and the intuition
  runs backwards here. A linear chain is `hops + 1` nodes so the budget excludes
  it on arithmetic alone — but a start that merely *has* a split is `hops + 2`,
  still two short: **15 of 240 options (6.2%) had a genuine split and still could
  not carry the required kinds**. The split is written down as its own guarantee
  so a future loosening of the budget cannot silently retire it, but it is the
  budget that does the work.

  **An Event node always finds an event**, and the pool makes that nearly free:
  all 16 events ship with a blank `where` and empty `tiers`, so nothing is
  placement- or tier-gated today, and 7 of the 16 carry no stat requirement at
  all. "No eligible event" is a content state that does not currently exist. If
  it ever does, the node **re-shows an event the run has already had**. An
  earlier draft specified relaxing the placement gate instead, which would have
  been a fallback that could never fire against a pool that could never empty;
  and relaxing the *stat* gates — the nine that ask for gold, keys, potions or a
  Health band — would fire "pay 5 gold" at a player holding none, with every
  interesting choice greyed out. A repeat is affordable and playable.

  Retires the escort (§7.5 — an Enemies node lands two bodies flat, a Champion
  one), shops at the ten hubs (§14.2 — a shop is a Shop node; §14.3's shelf is
  unchanged), and `RunDifficulty.is_boss_game`'s every-third-*game* capstone
  (§19.6 — every third *spawn event*, on top of whatever else was spawning, a
  failure spawn included).

- **Speed's clause had no subject, so it read as nonsense on 99 goals out of
  134.** An enemy-side `clause` is ANDed onto whatever goal the body is carrying,
  which can be any of the 111 — so it is not a sentence of its own but a phrase
  that has to survive being bolted onto someone else's. Dexterity and Strength
  name what their condition is about ("**you** must beat X bosses…", "**the
  difficulty** must be increased…"). Speed said only "must be beaten in X hours
  or less", and composed into

      Become undetectable and must be beaten in 2 hours or less
      Defeat 3 bugs and must be beaten in 2 hours or less

  — as though the disguise, or the bugs, were the thing to be beaten. It is
  worst on an `any time` body, where the sentence contains no game for a reader
  to recover the subject from, and least bad on a `game beaten` one, which is
  presumably why it survived. It now says "**the game** must be beaten in …".

  Found by composing every enemy-side status onto one body of each kind and
  reading the twenty-one resulting sentences, rather than by reading the
  clause on its own — where it looks fine, because the missing subject is
  supplied by the reader.

- **A goal row stopped claiming to be cleared, and the dead prose fields went.**

  Every body row opened with **"Cleared:"** — on an unticked row, on an arming
  row that will not resolve until the report, and on a counter sitting at 1 of 3
  with two bugs still alive. It was the one word on the line that was not true.
  Rows now read "Beat a game without using magic — Chosen"; whether one is done
  is already said by the box, the green wash and the sink to the bottom of the
  list. **The ledger keeps the word**, because a line is only written there once
  the goal has actually been met.

  **`StatusData.on_player_text` / `on_enemy_text` are gone.** They copied the
  sheet's prose into every status "for tooltips and the collection screen", and
  no tooltip and no screen ever read them — the engine builds every word it
  shows from the side blocks. That is not a tidy-up but the removal of a hiding
  place: both content errors this area has produced lived in exactly those
  fields and nowhere else (Marked shipped `achivements` for weeks; the player
  and enemy sides disagreed about RUN vs GAME). Neither reached a player,
  neither failed a test, and neither could. The prose still exists in the
  workbook, where it is the column a goal is authored in — and it is CHECKED
  there now rather than mirrored here, because `apply_goals_sheet.py` splices
  the goal back into the `Gain "…"` shape and fails loudly if that shape breaks.

  **A `game beaten` BOSS is a hard gate, and the spec now says so deliberately.**
  10 of the 14 are bosses; a boss is bomb-immune and refuses `instead` clauses,
  so the only thing that removes one is beating a game. Before `Ticked`, its
  restriction was tickable in the first five minutes of a game you then lost,
  which made the wall optional on the honour system. It is a wall again.

- **The checklist splits by WHEN a row settles, not by what owns it.** A
  `game beaten` body behaves exactly like a status goal — its box arms, nothing
  happens until the game is handed in, the report cashes it, a loss drops it —
  and it was sitting under a header about *bodies*, a few lines below the header
  naming the exact moment it is answered. Nothing on the row said which one it
  obeyed.

  So `Enemies` became **`Any time:`** and the `game beaten` bodies moved up
  under **`When beating a game:`** with the statuses and the level-up. The old
  name grouped by OWNER, which picked out the same rows only while every body
  resolved instantly; the new pair *is* the two values of the `Ticked` column
  that decides which section a row lands in. Nothing is lost by moving —
  `bind_row_to_body` does not care where a row lives, and a body's clauses and
  bonuses travel with it.

  **The box shape carries it too.** Every box on the list looked identical while
  a square one RESOLVES (confirm, the body takes its hit, no take-backs) and a
  round one only holds a claim. `UITheme.check_icon` grew an `armed` shape,
  applied in `_arm_winning_row` — which *is* the set of rows that arm, so the
  rule cannot drift from the behaviour. A `game beaten` body also wears a drawn
  pennant badged into its portrait (no glyph, so no font rebuild), and a counted
  goal's `+` / `−` stack to the left of its tally.

  **Two of these were only found by looking at the render.** The flag first sat
  BESIDE the portrait, which gave that row two leading elements where every
  other row has one and put its box 16px right of the two above it — three boxes
  doing the same job, not lining up. The fix (badge it onto the picture, centre
  the picture in a measured `LEAD_COLUMN_W`) overcorrected to 10px LEFT on the
  first try and stretched a 26px portrait to 44 on the second. All three states
  were caught by sampling pixels off a 1280×720 capture rather than by reading
  the code or squinting at a screenshot, which is exactly what the standing note
  in `docs/layout-review-backlog.md` says to do.

- **"run" was doing two jobs, so it stopped being the word for either.** A goal
  settled by beating a game and an enemy-side status clause both said "run", and
  they name different runs.

  A GOAL's run is the one you **win**, so all of them now say so: the last three
  "Beat a run while…" goals (Antonio Belpaese, Erratic Deck, Snecko), Dexterity's
  "on a winning run", the checklist header — **`When beating a game:`**, was
  `On a winning run:` — and both ledger lines that record one of those rows. The
  header and the two ledger lines stay three separate literals, because the loop
  does not get to depend on the checklist and the checklist must not reach into
  the loop for a word, and a new test asserts they agree.

  AN ENEMY-SIDE CLAUSE's run is **the one you do the goal in**, which may never
  be won: the clause rides whatever body it is on and 99 of the 134 goals are
  `any time`. Those keep the word and say which run they mean — "in the run you
  complete the goal in". One authored string cannot be right for both, since a
  status's `On Enemy` is written once and attaches to any body; wording it for
  the `any time` case is correct under both readings, where wording it for the
  winning run would be wrong on 99 goals out of 134.

  **Marked's `achivements` typo is gone**, and the reason it survived this long
  is the same reason none of the above ever reached a player: the prose columns
  are REFERENCE. What ships is built from the `*_Effect` columns, which have
  always spelled it `[achievement|achievements]` and contain no "run" anywhere —
  and `on_player_text` / `on_enemy_text` are exported and read by nothing. So
  this pass corrected the source rather than the build, which is worth doing
  precisely because `goals` is the source now: a source that says something
  different from what ships is the drift every check here exists to stop.

- **Zoe's goal names the perfect, and Burn's way out says "game".** Two wording
  edits with a reason each (`tools/_goals_zoe_and_burn_wording.py`).

  Zoe's is **"Perfect a game by beating it without losing"**, which puts the word
  back that the goals rewrite had taken out. The perfect-game flag is set by
  matching the condition's PROSE, so the rewrite silently switched it off; the
  entry below has the bug. Matching a paraphrase in code was the patch, and this
  is the fix — the goal now carries BOTH wordings `PERFECTED_WORDINGS` looks for,
  so neither is load-bearing on its own.

  Burn's `On Enemy` said "or instead beat a **run** while skipping or trashing
  4-X items/upgrades" while its `On Player` said "beat a **game**". The `goals`
  sheet carries only the PLAYER side of a status (Relation `modifies`), so the
  push fixed one half of a matched pair — the goal and the way out of it — and
  left the other contradicting it across two cells. **The five other statuses
  still say "run" in their `On Enemy` clauses** ("in the same run", "on a run
  where you beat X bosses"); those are paraphrases that do not contradict their
  own player side, so they are left for a deliberate pass rather than swept up.

- **The `goals` sheet is now the SOURCE, and the two columns it grew changed
  what a goal is.** The entry below this one built `goals` as a read-only view
  and said, in capitals, that anything typed into it was lost on the next run.
  It also predicted its own promotion — and the promotion is what happened,
  because the view immediately paid for itself: with 134 goals in one sorted
  column, **34 of them were rewritten into a single voice** in one pass. "Do not
  use magic" became "Beat a game without using magic"; "Perfect a Game" became
  "Beat a game without losing"; the three duplicated families the view exposed
  as difficulty ladders got the climbing counts it argued for (Skeletal Brute 2
  and Skeletal Bastion 3 where both had said "a skeleton"; Bullat 1 and King
  Bullat 2). That pass is not one you can do across six sheets at once, which is
  the whole argument for where goals are authored.

  So the direction is inverted. `tools/apply_goals_sheet.py` replaces
  `generate_goals_sheet.py` (deleted — a script whose only job was to overwrite
  the source is a loaded gun): `goals` is edited, and it is written out into the
  five sheets the generators read, including back into a status's `On Player`
  prose with the `Gain "…"` wrapper, the "You must", the consequence and the
  full stop spliced around the new wording. **`--check` runs in CI**, before
  `check_data_sync` — a goal that never reached its owner sheet cannot have
  reached `data/` either, and this names the real cause instead of the symptom.

- **A restriction stopped being tickable in the first five minutes.** The new
  `Ticked` column says WHEN a goal can be answered: `any time` (99 goals) or
  `game beaten` (35). It closes a hole that had been open since the checklist
  learned to resolve on the spot — "Beat a game without using magic" is not true
  until the game is beaten, so a box you could tick immediately was asking for a
  **promise** where every other row on that list asks for a **report**, and
  nothing stopped you ticking it and then going and using magic.

  The fix needed no new machinery, which is the tell that the shape was already
  right: `game beaten` rows arm and disarm freely and are cashed by the report,
  exactly as the status goals and the level-up always were, and they are
  mirrored into the review inside the ✓ Completed Game confirm — the moment they
  are last askable. A claim still ticked when the player reports a **loss or an
  escape is dropped**, because neither is a game beaten. Their own wording is
  what says so on the row, which is precisely what the rewrite above made true
  of all 35, so they needed a tint rather than a prefix.

  The three sheets with no `Ticked` column — `characters`, `curses`, `statuses`
  — take a **hard error** rather than a silent drop if one is authored there.
  Those goals are already settled by the run being won; a value that vanished on
  the way through would leave the goal behaving as it always had with the sheet
  saying otherwise, which is the exact failure mode `BODY_KEYS` exists to catch
  one floor down.

- **Incremental goals: a `+` counter where a tick box used to be.** The `Count`
  column is blank on 127 goals and 2-or-more on the seven that count something,
  and a counted goal is drawn as `−  2 / 3  +` instead of a box. Three rules
  make it a report rather than a promise, same as the above:

  **Only the last press confirms.** Every irreversible row on the checklist is
  guarded by one "did you really?", a counted goal has exactly one irreversible
  moment, and asking three times would train the player to click straight
  through the question that matters. **`−` takes a press back**, up until the
  target — the one answer on the list that can be walked back, because it is the
  only one that has spent nothing yet, and a stray press on a row you will press
  three times is a misclick rather than a decision. **The tally persists**
  across games and reloads: it lives on the body (`progress`, a new
  `BODY_KEYS` entry) because the body is what persists, a goal can be answered
  in any later game, and a counter that reset on the walk to the next game could
  never be finished. It starts over when the goal resolves, since `health` is
  how many more completions a body owes — a 2-Health body on "Defeat 3 bugs" is
  six bugs in two rounds of three.

  Never `1`: a counter finished on its first press is a tick box with extra
  steps, and the sheet rejects it rather than letting one through.

- **Every goal in the game is now in one place: the workbook's `goals` sheet.**
  A goal — the honour-system thing you go and do inside a real roguelike — was
  authored in six sheets in five different column shapes, and nowhere at once:
  `enemies`, `bosses` and `locations` each spell one as a `Goal Type` / `Goal`
  pair, `characters` calls it `Level Up`, `curses` call it `Condition`, and a
  status carries clauses that modify whatever goal you already hold. So "how
  many goals are there" was not a question anyone could answer without opening
  six sheets. `tools/generate_goals_sheet.py` builds the view: **136 goals** —
  64 enemy, 49 boss, 11 character, 7 status, 3 curse, 2 location.

  **It is a VIEW, and the script says so in capitals.** The owning sheets stay
  the thing you edit and this is rebuilt from them, so an edit made directly to
  `goals` is lost on the next run — the same rule `data/` lives under. `Tags`,
  and `Type` on the 21 rows whose owner never authored one, are blank because
  nothing upstream holds them yet; they are why this will probably be promoted
  to a source of truth later.

  **The first thing it showed was that the three duplicated goals are difficulty
  ladders.** Lined up, "Defeat a skeleton with a ball" is Skeleton Warrior
  (1-Low), Skeletal Brute (2-Medium) and Skeletal Bastion (3-High); "Shoot down
  a flying enemy" is Bullat and King Bullat at 1-Low and 2-Medium; "Mute the
  game" is Banshee and Green Banshee likewise. Three families asking for the
  identical thing at escalating tiers, which is the case for incremental goals
  (same verb, a count that climbs) rather than three accidents. Six sheets kept
  that invisible; one sorted column made it obvious.

  **A `Count` is filled only where the goal names a plain number of ticks** —
  an "at least" count ("Defeat 5+ bugs") or a leading fetch ("Obtain 1 key"),
  10 rows in all. A percentage, a clock and "Only use 1 hand" are deliberately
  left blank, because an empty cell is visibly unauthored and a wrong number is
  not. Statuses never get one: their X is a global that scales with intensity,
  not a tally ticked inside a single game.

  **`events` are deliberately out.** They carry goals through
  `add_goal "<text>" for <n> games -> <reward>`, the one shape with a duration
  and a payout attached, and they are being reworked. An event's `Requirement`
  (`gold>=1`) was never a goal — that is a gate the engine evaluates. `amulets`
  has an `Obtain Goals` column that is empty in all ten rows.

- **Speed's prose said a different function from the one Speed computes.** Both
  of its `statuses` prose cells spelled the time window `(1+(1/2)^X-2))`, which
  is wrong twice: the parens do not balance (two open, three closed) and the
  exponent groups as `^X` with a stray `- 2` rather than `^(X-2)`. The side
  blocks beside it were right all along
  (`{1.0+pow((1.0/2.0), (X-2.0)):hours}`), and so was
  `test_statuses.gd`, which has asserted the real curve — 3 hours, 2 hours,
  1h30m, 1h15m, 1h8m — since it was written. The sheet prose was the lone
  outlier, and now spells the identical expression so the two compare at a
  glance (`tools/_statuses_speed_formula_fix.py`).

  **This is the drift `StatusData` already warned about.** Its comment over the
  prose fields says they are "the author's intent, so a drift between the prose
  and the generated text is a content bug worth being able to see" — and nothing
  reads `on_player_text` / `on_enemy_text` at runtime, so the player never saw
  the broken formula. The author did, which is the audience that column has. It
  surfaced from lining up every goal in the workbook side by side, which is the
  argument for doing that on purpose.

- **Four games and four connections ported out of the workbook.**
  `tools/Roguelikes.xlsx` gained Driving Rogue and Kernel Hearts (Action) and
  Insider Trading and Lexispell (Deckbuilder), all 2026, taking `data/games/` to
  **882 games and 1286 connections**. The port is just
  `tools/import-games-godot.py` and the atlas re-bake it triggers: every
  connection name resolved, all four covers resolved out of `images2.0/games/`,
  and `atlas_layout`, `_c6` and `_c12` moved with the new stars while `_owned`
  and `_downloaded` did not, since none of the four is marked Owned.

  **Three of the four hang off Balatro and the fourth off Baroque (1998)**, which
  is the more interesting edge: Kernel Hearts is a 28-year reach back to a
  PlayStation roguelike, sourced to a video rather than to a dev quote.
  `check_map_sync.py` reads it as forward in time and says nothing, which is the
  check working — its backwards-in-time list is still the same three
  pre-existing pairs.

  **The covers landed a day before the sheet did, and that is worth knowing
  about.** The four PNGs were uploaded in one commit and the workbook carrying
  their rows in the next, 49 seconds apart — so a clone taken between the two
  sees four orphan covers, an unchanged `games` sheet, and a regeneration with a
  zero diff. There is no drift there to find: `find_cover` only ever looks up a
  cover from a sheet row, so art with no row is invisible to the importer and to
  every checker in the repo. If a port ever looks like a no-op, check that the
  workbook in the tree is the one that was meant, before concluding the sheet was
  never edited.

  **The prose counts were stale before this and are now current.** `CLAUDE.md`,
  `README.md` and `docs/games-first-redesign.md` each still said 873 games —
  four ports out of date, not one — so they now say 882. The 873 in
  `docs/map-organization-research.md` is left alone on purpose: it counts
  default-stroke *edges* on the hand-drawn map, and shares the number with the
  old game count by coincidence.

- **The abilities sheet's `Effect` column is now the behaviour.** Every other
  content type here reads what it does out of its own `Effect` column — tiles,
  units, pills, scrolls, potions, items. Abilities did not: the column was empty
  in all 31 rows, and each ability was a hardcoded branch in `GameLoop2` keyed by
  id. So adding a row to the sheet gave you a name, a type and a sentence, and
  nothing whatsoever happened on the board until someone edited a 6869-line
  GDScript file. The column now carries the same `trigger: op args` DSL
  `tiles2.0` and `units2.0` use, parsed into `AbilityData.triggers`, and the loop
  dispatches on that rather than on the id.
  - **`X` and `Y` are resolved at the BODY, not at the catalogue.** They are the
    row's own argument slots, spelled as the `Description` column already spells
    them, so `Infliction (2, Burn)` and `Infliction (1, Stun)` are one authored
    row with two sets of arguments — which is exactly why the catalogue cannot do
    the substitution and `BodyFacts.resolve_op_args` can.
  - **The op vocabulary is the seam, and it is checked from both ends.** An
    ability built out of ops that already exist is a sheet row and nothing else.
    The generator *refuses to write* a row naming an op outside its list, and
    `test_enemy_abilities.gd` checks `GameLoop2.ABILITY_OPS` agrees, so an
    unimplemented op is caught when the sheet is regenerated rather than shipping
    as a silent no-op while the enemy card goes on promising it.
  - **Two of the authored effects were wrong on the first pass and the suite
    caught both**, which is the argument for the behaviour being data. Aftermath's
    argument is a tile and its sentence spells it `X`, but the slot is a *named*
    one so the parsed row carries it in `arg` like every other `Y`. And a status
    gain under `first_turn` has to spend the body's turn (Defensive Stance's
    Dexterity *is* its turn) where Ritual's under `turn` must not, or the Strength
    is pointless because a body that never attacks never spends it — `free` is how
    the sheet says which it means.

- **Restless Remains**, the sheet's new ability, is the first thing built that
  way: `death: leave_corpse 1 revive=game_end`. **It is not Undying, and the
  difference is the whole ability.** Undying owes the board a body back at the
  start of the *next* game, at the rightmost column and a phase further on — a
  game of respite and then a fresh problem at the far end of the board. This
  leaves something lying *where it fell* that gets back up when you finish the
  game, unless you spend the turns to put it down properly first. Undying is a
  delay; this is a decision. The corpse is inert — it neither closes nor swings,
  because a corpse that still hit you would be Undying with extra steps — and it
  keeps its ability list so the body that gets up is the body that went down.
  Skeleton Cat carries it.

- **Five new enemies and nine retuned characters**, ported from the sheet: Pacer
  (Isaac) and the Mewgenics family — Caveman Woman, Fetus, Skeleton Cat, Stem Cat.
  Caveman Woman's Entry Summon names `tag:baby` and the Fetus carries that tag, so
  the pair works as authored.
  - **The Erratic Deck's reward needed two fixes to survive the regeneration.**
    Her cell changed from "Gain +1 Scramble" to "Gain +1 Random Card", and neither
    side of the pipeline could express it: `parse_reward` had no Card branch, so
    regenerating rewrote her `level_up_stats` to `{}` with `reward_type` `&"none"`
    — a level-up that pays nothing, which is Rodney's "+1 Loot" bug over again.
    And `GameState.grant_level_up` had no `"card"` arm either, so even a correct
    row would have fallen through to `_: pass`. `CharacterData` has documented
    `&"card"` since the type was written and nothing had ever produced one.

- **The overworld reminds you to change your Twitch category when you pick a
  game.** The run's whole loop is leaving the program to go and play a real game,
  which makes a stale category a mistake with no symptom on this side of the
  screen: the run looks right, the overlay is correct, and the one thing that is
  wrong is the one thing you cannot see from where you are sitting. It goes
  unnoticed for as long as the game takes. It posts at each of the four places a
  game is committed to, names the game, and is a notification rather than a modal
  because it is a chore and not a decision. Nothing here talks to Twitch — no
  token, no API, no network call — and the toggle is under Stream overlay.

- **The OBS route map's arrows were landing nowhere near the rungs they join.**
  `layoutWires` measured the boxes with `getBoundingClientRect()` — screen pixels,
  every transform already applied — and wrote those numbers into the SVG's
  `viewBox`, which is in *layout* pixels. It divided the `.map-fit` squeeze back
  out but not the `.map` stage scale, so on any source that is not exactly the
  stage's own 2560x1440 every wire was drawn at `--stage-scale` of its proper
  length and pulled toward the middle, touching nothing. At the 1920x1080 the
  README recommends that is 0.75, so the only size it ever looked right at was one
  nobody runs.
  - **Every existing check passed on it.** There were eleven wires, they were
    straight, none was zero-length and each had an arrowhead — they simply were
    not touching anything. `check_overlay.js` now pushes each wire's endpoints
    through `getScreenCTM()` and asserts they land on one rung's right edge and
    another's left. The resize check moved onto the same assertion: it used to
    compare the path `d` before and after and expect it to *change*, which the
    fixed stage had already made wrong — a correct `d` is the same string at every
    source size, so that check could only pass while the bug was present. It went
    green on the bug and red on the fix, which is the hazard of asserting on a
    proxy.

- **A shop is a place you decide something in, so the shelf says what it sells.**
  The shop panel led with the hub game's name and a sentence explaining that what
  you don't buy stays here — two lines of furniture, printed at every hub, on a
  page that is standing on that game already. Under them each shelf row carried
  art, a name and a price, and the one thing you actually decide *on* — what the
  relic does — was behind a click. The header is now just "🛒 Shop", the rule
  about the shelf persisting is the panel's tooltip, and a row carries the item's
  description across its full width under the art and the price. Rows also wear
  their rarity the way the pack does (`UITheme.item_color`, tinted fill and a
  matching border) instead of saying it only in the colour of the name, which was
  the one thing on a row allowed to trim to an ellipsis.
  - **The height came out of the LEFT column, which is where it was sitting.**
    The board is at its floor while it shares its column
    (`FIELD_HEIGHT_BUDGET_SHARED` clamps a 4x4 to `CELL_MIN`), so the obvious
    source had nothing to give. But a page's height is the taller of its two
    columns, and on a hub's page that is the checklist on the left by about sixty
    pixels — the shop is on the right, so the room was already there unused. The
    row went 58 → 98px and the page did not move at all.
    `test_the_page_still_fits_the_window_with_a_shop_on_it` walks all ten hubs
    and is what holds it.

- **Teleporting out of a game is not handing the game in.** A teleport forces an
  escape past `can_escape()` — the loot is what pays for the door — and the
  escape was being charged the full price of finishing a game, the extra turns
  the Amulet's pull owes included (§7.4). On the doorstep that is two free swings
  at a player who just spent a scroll to get *away* from the board, which made
  the one thing a teleport can do that nothing else can — get you out of a game
  that is killing you — the use most likely to kill you. Every teleport off a
  game in play now passes `free_exit` (the Scroll of Teleportation, the Telepill,
  Ride the Bus, the card teleports): the goal-enemy still follows, the game is
  still uncredited, the evening is still spent, and the board gets nothing.
  `GameLoop2.beat_game`'s new last argument is the whole of the waiver, so every
  other caller keeps paying and the one report that doesn't has to say so.

- **"✦ Show on map" showed nothing.** Run History lays its strip over the Atlas
  and the button frames a run's route on the sky behind it — then called
  `_finish`, and `finished` is the signal the host closes that map on. The button
  aimed the chart and shut it in the same click. The hand-off is its own exit now
  (`handed_to_map`): the strip goes away, the sky stays. The reason it shipped is
  worth keeping — the test covered `AtlasView.frame_games` in isolation, which
  was never the broken half; there is now one that drives the button's own
  function and asks whether the map is still up.

- **The tier list's beaten count is legible, and a dragged cover is held where
  you grabbed it.** The ⚔ badge over a tile was `FONT_TINY` scaled by the board's
  fit and floored at 8px — and the board sits under 0.8 scale for anything but a
  small collection, so what shipped was 8px of gold over cover art. It is
  `FONT_LABEL` with a `FONT_SMALL` floor and a 3px opaque outline now; the badge
  is anchored inside the art box, so a bigger number cannot grow a tile or push
  the board past the window. The drag preview was a bare 64x64 square pinned to
  the cursor by its top-left corner, which is neither the tile's shape nor its
  size — it is the tile now (live rect, same panel, gold border to read as
  lifted), offset by the grab point, so the pixel under the cursor stays under it.

- **The Collection's detail pane is a pane, not a page.** It was 380px — almost a
  third of the widest screen in the game — because the text was allowed to set
  its width, and on the Games tab it opened with 320px of box art, so every fact
  about a game started below the scroll line. The pane is 300px, sized off the
  biggest picture in it rather than off a sentence; the games cover is half what
  it was and stands *beside* the name, year, tags and lifetime record instead of
  over them; the record is a line in the two glyphs it wears everywhere else
  rather than a "📊 Tracked Stats" heading and two rows; and Play and Steam share
  one row. Every other tab's art is exactly the size it was — an item you opened
  the pane to look at is the one thing that should not shrink. The width goes
  back to the grid, which is another column of covers while you scan 865 of them.

- **A speedrun clock, on the stream and in the panel.** A run is a stack of real
  games played one after another, which is a speedrun with unusually long splits,
  and nothing was timing it. `RunTimer` (a new autoload, the 27th) keeps three
  numbers: this game's split, the run's total, and a banked split per game
  finished. The overlay draws all three — the clock card is on the default page
  and has a source of its own at `timer.html` — and the same numbers sit beside
  the cover in the Now Playing panel, because a clock that only exists inside OBS
  is a clock the player has to alt-tab to read.
  - **It starts when the run STANDS ON a game, not when ▶ Play is pressed.** The
    Play button only exists for games with a launch target authored, which is a
    small minority of the roster — a clock hung off it would read zero for most
    of a run. It stops when the game is reported, and all three ways a board can
    close bank a split: beaten, missed, *escaped*. An escape that left the clock
    running would run forever.
  - **A lost attempt does not stop it**, it banks one. A speedrun clock counts
    your failures, so the game clock runs straight through a reported death and
    the attempt closes as its own split — a game's entry reads as the list of how
    long each try took, the winning one included. Undoing an attempt hands that
    time straight back to the running try, because `undo_attempt` puts the run
    back to before the tick and the clock is part of "before the tick".
  - **Time accumulates while the game is OPEN**, as a `_process` sum rather than
    the difference of two timestamps, so a run left overnight comes back where it
    was. It rides the save: a run played over three evenings is one run.
  - **The page ticks it itself, and that is what keeps the file quiet.** The
    running seconds are excluded from `ObsCompanion`'s content dedupe — they
    change every frame, so leaving them in would have rewritten `state.js` four
    times a second for the whole of a run in which nothing else moved — and
    `overlay.js` counts forward from the moment each reading arrived, measured
    against its own clock so a skew between the game's machine and OBS cancels.
  - `check_overlay.js` is where the ticking is proven (GUT cannot see a browser):
    that the clock counts forward with no payload written, that a stopped clock
    stops, that an hour reads as an hour rather than as 70 minutes, and that a
    nine-second split is padded like a thirty-minute one. Its contrast sampler
    was clipping its screenshot at a fixed 520px, which the new card pushed the
    checklist past — it now clips to the page, because a sampler reading outside
    its own texture is worse than no sampler.

- **Every large cover wears the tier the player put it in.** The tier list is the
  one opinion the player has recorded about a game, and it was readable on
  exactly one screen — so the collection, the game-choice modal, the offering
  cards and the rest were showing games the player had already ranked and saying
  nothing about it. `UITheme.attach_tier_badge` hangs a pill in the top-right
  corner of the art, and every screen that draws a cover above about 72px calls
  it: the collection grid and its detail panel, the game-choice modal, the
  offering cards, the route ladder, the atlas card, the Now Playing panel, the
  rate modal, and the run-over and run-history screens. The tier screen itself
  does not — the row a game sits in already says its tier.
  - **The colours moved to `UITheme`** from `TierListScreen`. The colour *is* the
    content on a tier list, so a badge in a different red from the row would be
    two answers to one question; there is one list now and both read it (the
    screen keeps its old constant name as an alias).
  - **A pill, not a circle, and never truncated.** Tier names are editable, so a
    tier renamed to "Masterpiece" is drawn as "Masterpiece" — a tier the player
    renamed is a tier they care about the wording of. An unranked game draws
    nothing at all rather than an empty badge, which would otherwise be a pill
    meaning "no opinion" drawn 865 times.
  - **Centred ON the corner rather than inset inside it**, 22px tall: half of it
    hangs outside each of the two edges it meets, which reads as a mark pinned to
    the picture and gives back the corner of the art it was standing on. The
    overhang is the badge's HEIGHT on both axes rather than its width, so a long
    tier name grows leftward into the art and every corner looks alike. A cover
    drawn inside a clipping parent — the collection's plate, which is what keeps
    square art inside its rounded corners — gets an unclipped layer for the badge
    rather than the clip being switched off under it.

- **An incremental relic's counter stops standing on its own art.** It was a
  rounded plate of 10px text inside a 3px content margin and a 1px border —
  about 20px on a 34px tile, so the footnote covered better than half the picture
  it was a footnote to, and the digit sat high in it because a Label's line box
  is taller than its glyph. It is a 14px round pip now, sized outright rather
  than padded, pushed 3px past the corner so it overhangs into the tile's own
  margin instead of the art, with the digit centred in both axes. Two digits grow
  it sideways into a capsule of the same height rather than making it taller.

---

- **`data/` regenerated from the new workbook: twelve bodies ship, five change.**
  The uploaded `tools/Roguelikes.xlsx` carried rows the repo had not been
  regenerated against, so `check_data_sync.py` was reporting 17 files of drift.
  This is the regeneration, nothing hand-written — the generators' output,
  committed as they wrote it.
  - **Seven new bosses**: `Chubs & Nubs` (Mewgenics, *eat something smelly*),
    `Gremlin Nob` (Slay the Spire, *taunt at someone*), `Resourceful Rat`
    (Enter the Gungeon, *beat a mini-game inside of a game*), `The Needle`
    (Balatro, *only use 1 hand*), `The One Who Waits` (Cult of the Lamb,
    *enter or create a religion*), `The Rainmaker` (Isaac: Rebirth, *take a
    shower*) and `Wallmonger` (Enter the Gungeon, *destroy a wall*). The One Who
    Waits is the hardest body in the folder at difficulty 3 / 9 damage.
  - **Five new goal-enemies**: `Bullat`, `King Bullat` and `Fungun` (Enter the
    Gungeon), `Chrome Pyramid` (Caves of Qud) and `Floating Eye` (NetHack,
    *do not use melee attacks* — the restriction the body is famous for).
  - **The numeric bounties all halved**, uniformly: `attack_fly`, `bony`,
    `goblin` and `spider` go from *Defeat 10+* to *Defeat 5+*. All four moved,
    which is what tells you this is a balance pass in the sheet rather than a
    partial drift — those four are the only `Defeat N+` goals in the roster.
  - `keybullet_kin` gains `tag = &"bullet"`, which is the tag the three new
    Gungeon bodies carry; it was the one bullet already shipping without it.
  - `Bullat` and `King Bullat` share *shoot down a flying enemy*. Deliberate and
    already the shipped pattern — *defeat a skeleton with a ball* is carried by
    three bodies and *mute the game* by two.
  - Checked, not assumed: every referenced PNG exists under `images2.0/`, every
    `source_game` resolves to a real row in `data/games/`, and `Data` now loads
    59 goal-enemies and 47 bosses (up from 54 and 40). `check_data_sync`,
    `check_doc_paths` and `check_map_sync` are all clean afterwards, and the
    workbook still has its eight charts.

- **Seventeen picked bodies with no goal yet, written down with a proposal
  each.** `docs/goal-enemy-candidates.md` gains a **Bodies waiting for a goal**
  section — the opposite of how the rest of the file was built, which started
  from a goal and went looking for a body to carry it. Each row gets a proposal,
  a fallback, and a note on whether the line is already taken.
  - **Three of the picks were already candidates** and want nothing: `The Lich`
    (Loop Hero), `Book of Stabbing` (Slay the Spire) and `Mithrix` (Risk of Rain
    2). Mithrix is worth revisiting though — *win without a single passive item*
    describes what that fight actually does (it steals your items in its last
    phase) better than the goal its row carries.
  - **Four of the proposals were checked against the file and moved off a
    collision.** Zodiac punishes movement, but *win a fight without moving* is
    DCSS's Oklob Plant, so it takes *make an enemy fire at the square you just
    left*. Maris puts you to sleep, and *go to sleep* is Lagavulin's, so it takes
    the other side: *put an enemy to sleep*. Knowledge Demon's *choice* between
    two curses is the free one — *get cursed* (Hecate) and *carry four* (Xucat')
    are both spoken for. Crewmate is kept off Zombalatro's line, which is about
    roguelike references specifically.
  - **Two need a source before they need a goal**: `King Vermin` (no game named,
    and Hades' `Gigantic Vermin` is already live) and the Downwell body that
    would carry *stomp on something* — the goal is free, the body is not picked.
  - Mewgenics, Nightreign, Slay the Spire 2, Uma Musume and the Vampire
    Survivors crossover stage were read for this; the Vampire Survivors wiki
    says its crossover names are reconstructed from internal IDs, so those two
    need their spelling confirmed before they ship.

- **A fourth wiki pass, the last unconfirmed rows closed, and the paste rehearsed
  and rolled back.** `docs/goal-candidates.csv` goes from 301 rows to **316**
  across 80 games. The workbook is still edited by hand and uploaded, so
  `tools/Roguelikes.xlsx` and `data/` are deliberately **untouched** — the paste
  waits for whoever owns the file, and `tools/_candidates_to_sheet.py` is the one
  command that performs it.
  - **Ten more wikis** (Shotgun King, Diablo, Wizard of Legend, Halls of Torment,
    The Last Spell, Don't Starve, Super Auto Pets, Dungeonmans, Torneko's Great
    Adventure and POWDER) for 15 rows. Moonlighter, Roguebook, Deck of Ashes,
    Neon Abyss and Dicefolk were read and dropped whole rather than padded.
  - **The `Confidence` column is closed.** All 14 rows the first pass could not
    confirm were checked against a wiki page — Aleax, Voidling, Skeletal
    Juggernaut, Chicken Walker, Bamboozle, Krunker, Brogue's captive Ogre, Death
    Metal, Byarrrith and Halpharrr, Plague Bringer, The Architect, Bee Queen,
    Avowed Gladiator, Ragewing Assassin. All fourteen are real and all fourteen
    kept their goal; **two were filed under the wrong game** (Avowed Gladiator
    and Ragewing Assassin are Monster Train **2** enemies). No `?` rows remain.
  - **The paste was rehearsed end to end and rolled back**, which is where the
    rest of this entry comes from: the sheets went to 279 and 131, `data/` was
    regenerated, and the full suite and every content check came back green
    before the workbook was restored byte for byte. What the rehearsal found is
    fixed in the code, so the real paste does not have to carry it.
  - **Nothing drew a body with no picture.** `BattlefieldView` set
    `art.modulate = accent` on a TextureRect with **no texture** and called it a
    tinted silhouette — that paints nothing. And `ReportChecklist._enemy_icon_rect`
    returned **null** for such a body, which cost more than a picture: the buff
    strip hangs under that chip, so an artless body's statuses had nowhere to be
    drawn and its checklist row silently stopped agreeing with the board. Both
    now draw the body's **initial**, the way the games this one is played on top
    of drew their monsters before anybody had art. Dormant while all 94 bodies
    have art; the first thing you would see the moment 316 that don't arrive.
  - **`test_obs_companion`'s "every body in the roster has a face" became a
    ratchet**, and four `test_overworld2` portrait tests now **arrange** an
    arted body instead of waiting for the roll to hand them one. Both were
    written when the roster was 94 rows that all had art, and both would have
    gone quiet or red under an artless one — the four portrait tests by silently
    skipping, which this project reads as a case the suite has stopped covering.
  - **`tools/check_goal_candidates.py` now handles both sides of the paste**: a
    row that has not shipped must not collide with anything already live, and a
    row that has shipped must still match its sheet row **cell for cell**. Today
    it reports `0 shipped, 316 pending`.
  - **`test_atlas` failed on every SECOND run of the suite**, for reasons that
    predate all of this: `before_all` called `load_layout()` with no argument,
    which reads a **persisted** preference that the suite itself writes
    (`test_profiles` and `test_ownership` both switch the filter to OWNED). So
    "every game in the catalog has a star" compared 865 games against the
    525-star owned sky. The full-sky tests now name the full sky.
  - **`docs/goal-enemy-candidates.md` was reorganised** around what it is: status
    and the paste command first, then the file's conventions, the six rules a row
    has to pass, the numbers, and where the rows came from pass by pass. Its
    counts are generated from the CSV rather than retyped.

- **Eleven more wikis in the candidate file, aimed at the pool that was still
  thin.** `docs/goal-candidates.csv` goes from 280 rows to **301**. The second
  pass left **Strategy** the smallest pool at 27 rows, so five of this pass's
  eleven games are Strategy — Slice & Dice, Shogun Showdown, Dome Keeper, Legend
  of Keepers, Ring of Pain — and it ends at **37**. Deckbuilder takes Backpack
  Hero and Across the Obelisk; Traditional takes Jupiter Hell, Rift Wizard and
  Hoplite; Action, the biggest pool at 117, gets one game (Gunfire Reborn) and
  two rows on purpose.
  - **Legend of Keepers is where `Defeat a hero` finally comes from.** You play
    the dungeon in that game, so its enemies are the heroes raiding you — a body
    the first 280 rows had no owner for.
  - **Hoplite gave up the two best rows of the pass** because it is small enough
    that each demon is one rule: its Archer cannot attack an adjacent tile, so
    the goal is *beat a ranged enemy by standing next to it*; its Wizard will not
    fire through another demon, so the goal is *use an enemy as cover*. Neither
    idea was anywhere in the file.
  - **Three whole games were dropped rather than padded.** Fights in Tight Spaces
    landed on rows that already exist (armoured, outgunned, grabs you,
    surrounded) and its one free idea is Flaming Fatty's *push an enemy into
    fire*; Moonlighter's mimics, repair golem and first boss are all spoken for;
    Dicefolk never surfaced a single creature name through search. One row was
    cut (`Elite Lobster` — *a giant crustacean* and *a giant serpent* are the
    same row twice, from the same game) and one reworded (Dome Keeper's `Tick`,
    off Isaac's Larry Jr.).
  - `tools/check_goal_candidates.py` gated all of it and stayed green; the
    frame-stripped similarity scan over every pair is what caught the Lobster and
    the Tick. Four new overlap-ledger entries say why the pairs that survived are
    not duplicates.
  - Written down rather than glossed: this pass is **boss-light** (4 bosses in 21
    rows against the file's 28%), because search surfaces a small game's ordinary
    roster before its bosses. And the yield per game keeps falling for one
    reason — the egress proxy blocks the wikis, so every row in this file was
    written off a search summary, and the games left are the ones where you have
    to open the bestiary.
  - `data/` and `tools/Roguelikes.xlsx` remain untouched.

- **Thirteen more wikis in the goal-enemy candidate file, and the audit is a
  script now.** `docs/goal-candidates.csv` goes from 243 rows to **280** — 37
  new candidates across 13 games that had never been read: Angband, ADOM,
  Dungeons of Dredmor, Shiren the Wanderer and Tangledeep; FTL, Into the Breach
  and Dwarf Fortress; Dicey Dungeons, Hand of Fate and Peglin; Spelunky Classic
  and UnderMine. All 13 are owned and already in `data/games/`.
  - **The games were chosen where the file was thinnest, not where the games are
    famous.** Traditional was the starved pool and takes 16 of the 37 rows;
    Strategy was the smallest at 18 rows, so three of the thirteen games went
    there (FTL, Into the Breach, Dwarf Fortress) and it ends at 27. Action,
    already the biggest, takes 4.
  - **`tools/check_goal_candidates.py` is the first pass's prose audit as a
    check**, and CI runs it: the enums, `Health` 1, the Damage-by-tier mapping,
    the Size grammar (parsed with the generator's OWN `parse_size` rather than a
    copy), a duplicate Name / File / Goal / slugified id inside the file or
    against the live sheet, a `Game` the catalog does not spell that way, and a
    `Type` that disagrees with the game's own type.
  - **It found five wrong rows in the first pass's own work** the moment it ran:
    Kecleon, Groudon, Zapdos, Rayquaza and Primal Dialga all named their game
    `Pokemon Mystery Dungeon`, which is not a game — the catalog has six
    Pokémon Mystery Dungeon titles and no such string, so `source_game` would
    have pointed at nothing. They are now split by where each creature actually
    lives. Nothing else in the 243 failed.
  - **Six of the new rows were cut for reading like rows that already exist** —
    Spelunky Classic's `Ghost` and `Olmec` (both already in the file under
    another game), Into the Breach's `Burrower` (Magma Worm burrows already),
    Peglin's `Knight Knight` (Death Metal is armoured already), Tangledeep's
    `Duke Dirtbeak` and Spelunky's `King Alien Lord` — and one, UnderMine's
    `Seer`, was reworded off Dead Cells' Concierge rather than cut. A
    frame-stripped similarity scan over every pair is what surfaced them; the
    ten neighbour pairs that survived it are now in the overlap ledger with the
    reason each is not a duplicate.
  - Still open and now written down: Tangledeep, Peglin and Spelunky Classic are
    under-read (their wikis stopped surfacing bodies through search), UnderMine
    gave up two bosses and no ordinary enemies, and the 14 `?` rows are all
    still the first pass's — none of the 37 new rows needed one.
  - `data/` and `tools/Roguelikes.xlsx` are untouched, as the candidate file has
    always been: it is a paste queue, not content.

- **The menu's art falls in from the top, a little faster, without the stutter.**
  Four things about `MenuFallingArt`, three of them measured rather than guessed:
  - **The opening fill comes in over the top edge like every other piece.** It
    used to be scattered across the visible height so the menu came up busy, and
    that cost the effect both of the things it was opening wrong: the art was
    simply THERE when the menu appeared rather than falling into it, and the
    pieces dealt into the bottom third landed inside the fade-out band — so the
    menu opened on a spread of half-faded pictures sliding off the floor. That is
    one call site (`_spawn` lost its `above` argument, because there is no longer
    a case where it is false).
  - **A little faster**: 26–58px/s to 38–84px/s. The slowest piece used to take
    28 seconds to cross a 720p window, which is less "falling past" than
    "hanging"; it now takes 19.
  - **The bake is budgeted in TIME, not in jobs, and the resize halves first.**
    This was the stutter. Baking was three jobs a frame, and a job's cost is not
    one number — over the real pool the median was 1.9ms and the worst 38ms,
    because a game cover is a 528x704 PNG to decode and resample where a pill is
    16x16. Three big ones landing together was **88ms, five dropped frames**, and
    which frames got them depended on how the queue happened to shuffle: exactly
    the shape of "it stutters sometimes". Two fixes, both measured: a 3ms-per-frame
    budget checked AFTER each job (so a job bigger than the budget still runs and
    the pool can never stall), and `_shrink_to`, which box-halves an image to
    within 2x of the target before it hands the rest to Lanczos — a cover's
    resample went from 10.1ms to 2.5ms that way, and it is if anything cleaner,
    because every source pixel is averaged in on the way down. **Together: the
    worst frame 88ms → 12ms, and the whole pool ready in 336ms rather than 1072.**
  - **A hitched frame no longer teleports the art, and a frame allocates nothing.**
    Movement is delta-scaled, so any long frame — from anywhere, not just from
    here — moved every piece that long frame's worth in one go, which is the jump
    a player reads as a stutter; a step is now capped at 1/30s. And `_redraw` was
    building two fresh Arrays of up to 72 fresh Dictionaries every frame, ~8,600
    dictionaries a second thrown away to copy five values out of dictionaries that
    already held them. The two draw batches are kept and refilled with the pieces
    THEMSELVES, with the faded alpha written back onto each piece as `draw_alpha`:
    the steady-state frame went from 165µs to 90µs and from 387µs to 150µs at its
    worst.

- **The tier list shows more of each cover.** The beaten count (`⚔ 3  👑 1`) was a
  row of its own under the art, which cost every tile a line of text plus its
  separation — around a fifth of the box, taken off the one thing a tile is for.
  It now sits in the bottom-left corner ON the cover with no plate behind it, kept
  readable by a 2px outline rather than by a background: an outline costs none of
  the picture, and it works over a bright cover and a dark one alike where a
  single font colour does not. The cover takes the tile's whole height. The badge
  still comes off a heavily shrunk board at `BADGE_MIN_SCALE`, which is unchanged.

- **The compendium's Loot sub-tabs stopped pushing their own Close button off the
  screen.** Picking Pills, Potions, Cards or Wands widened the whole modal and
  carried the header's ✕ Close past the right edge of the window. The cause was a
  Label: each sub-tab writes its own one-line note into the sub-tab row, the note
  had `autowrap_mode` OFF, and a Label that does not wrap reports its whole line
  as its MINIMUM width — so the note was not sharing that row, it was setting it,
  and through it the compendium's minimum width (1405px of a 1280px canvas at the
  worst). A PanelContainer that cannot fit GROWS rather than shrinking, which is
  why the symptom was the panel moving rather than the text clipping. The note
  wraps now, so its minimum is its longest word. `test_screens_fit.gd` had only
  ever measured the Loot tab in the sub-tab it opens on; it measures all five, and
  names the ✕ Close button separately, because "the way out moved" is the whole
  symptom.

- **The menu's art fills more of the screen, and the characters are in it.**
  `MenuFallingArt` now carries 72 pieces rather than 52 in slightly wider columns,
  with the pools grown to match — both are sized off `PIECE_COUNT`, because
  `_spawn` refuses to put a picture on screen that is already on it and a pool
  only a little larger than the screen holds runs its free list dry and lets the
  fallback kind quietly bend the mix. Two changes worth the words:
  - **The eleven playable characters fall past too**, taken off `Data` whole
    rather than shuffled in with everything else. Eleven portraits against some
    250 other small pieces is about five of a 112-entry pool drawn at random, and
    on an unlucky launch none at all; a roster that shows up some nights and not
    others is a bug nobody can reproduce. They fall at the two-cell size — a
    character is not a pill, and nothing here stands on the grid for a footprint
    to be read off.
  - **The top no longer fades pieces in.** The fade-in band covered the first
    tenth of the height, which is exactly where a piece is newest: the eye that
    followed one down watched it appear out of nothing. Taking it away exposed
    what it had been hiding — `_spawn` could drop a fresh piece a fifth of the way
    DOWN the screen. Pieces now enter wholly above the top edge at full alpha,
    staggered over a third of a screen so the returns are not a row of arrivals on
    one invisible line. The BOTTOM fade is untouched; that one is what makes the
    floor read as a drop rather than as an edge the art slides under.

- **A Collection tile is a picture with a caption again.** The compendium's grid
  had drifted into a wall of captions with thumbnails: an item was 50px of art in
  a 110px cell, and an enemy could stack four lines of text under a 58px picture.
  The art grew INTO the slack the caption had been holding rather than the cells
  growing — a cell is still about as wide as it was, so a row still fits the same
  number across — and the caption is now the name plus at most one line of
  whatever the tab is sorted by: type and tier on an enemy or boss, the rarity on
  an item, an event or an object, nothing at all on a character. Damage,
  footprints, health, choice counts and tag lists all came off the tiles. Every
  one of them is still in the DETAIL panel, where the footprint is a drawn board
  rather than "▦ 2 x 2" — which is the reading that was worth having anyway.

- **The main menu has the game falling past it.** §7 of
  [`docs/layout-review-backlog.md`](docs/layout-review-backlog.md) — the emptiest
  screen in the project, a 320px column centred in a 1280px canvas in a game whose
  whole substance is pictures. `MenuFallingArt` fills the two-thirds that said
  nothing: enemies, items, loot and game covers drifting down BOTH sides of the
  button column, each tumbling slowly at its own rate and in its own direction,
  fading in at the top and out into the dark at the bottom. They fall at constant
  speed rather than accelerating, because they are falling PAST rather than away.
  It keeps running under the modals, so the menu behind the character picker is
  alive rather than frozen, and there is a toggle in Settings under Display.
  **Drawn, not scene-graphed.** Fifty-two rotating `TextureRect`s would be
  fifty-two Controls re-sorting every frame; these are fifty-two entries in an
  array drawn in one `_draw`. The cost of that choice is that a texture filter
  belongs to the CANVAS ITEM rather than to the draw call, and this art spans
  `AttackFly` at 19x10 and a game cover at 528x704 — so the pieces are split
  across two layers, NEAREST for pixel art and LINEAR for everything else, sorted
  by `UITheme.is_pixel_art`.
  **Three things were wrong on the way, and none of them was visible in the
  code.** The mix was **all one kind**: pieces filled to their count inside the
  first second while the texture pool was still decoding, so every one came from
  whatever had loaded first — measured at *0 covers of 52 on screen*, with the
  intended share only arriving as pieces recycled half a minute later. Nothing
  spawns now until the pool is whole, and the opening fill scatters across the
  screen rather than dropping in from above. Sprites with a **baked-in background
  fall as tiles**: all 28 of `wands_unidentified/` are 16x16 with an opaque teal
  ground and showed as teal diamonds — they are RGBA files in which every pixel is
  alpha 1, so having an alpha CHANNEL proves nothing, and the guard is
  `_is_cutout` (does the border have a see-through pixel?) rather than a look at
  the format. Seven of the 54 enemies and four of the 40 bosses are the same, so
  dropping the folder was not the whole fix. And **covers cannot be held at source
  size** — 336 at 528x704 is 236 MB on disk and ~1.5 MB each in memory, the exact
  trap this project already hit once at startup — so a fixed pool of 26 is baked
  down on the way in to about the 96px it is drawn at, a few textures per frame so
  the startup screen never hitches.
  **A big enemy falls as a big picture.** Sixteen enemies are 2x2 on the
  battlefield, one is 2x3 and one 3x3 (§7.3), and at a pill's size they all read
  as the same weight of thing. The enemy art therefore comes from
  `GoalEnemyData` rather than from `images2.0/enemies/` — the resource carries
  `footprint_rows()` / `footprint_cols()` beside its `image`, and the folder has
  the pictures and knows nothing about the grid. A piece is drawn at the bounding
  box's longest side times the base edge, so a 2x2 takes twice the edge and four
  times the area, exactly as it does standing on the board. Measured: 1x1 at
  25-66px, 2x2 at 90-118, 3x3 at 113-131.
  **That immediately broke the menu's own column**, which is the kind of thing
  only a bigger sprite finds: `_column_x` placed a piece's CENTRE at the clear
  band's edge, so a 138px enemy reached 69px across it and into the buttons. It
  holds back half the piece's width now. The test that should have caught it
  did not, because it subtracted that half-width where it needed to add it — it
  flagged a piece only once its centre was already well inside the band, which no
  piece ever was. Both are fixed.
  **No picture falls twice at once.** With 52 pieces drawn at random from a pool
  near 116, duplicates were constant, and two copies of one enemy drifting past
  each other reads as a glitch rather than as variety. Each pool entry is now
  taken off a free list when a piece claims it and handed back when that piece
  recycles — so the screen is 52 distinct pictures, verified stable across 600
  recycles with the free list neither leaking nor growing.
  `test_menu_falling_art.gd` pins the parts that were wrong: that the mix holds
  both kinds, that nothing spawns before the pool is whole, that the button
  column stays clear of WHOLE pieces, that both sides are used, that the tumble
  varies in rate and direction, that an opaque sprite is rejected, that a bigger
  footprint really is drawn bigger, and that no picture is on screen twice.

- **Every font size in the game is now on the type scale, and the Collection's
  grid shows its covers whole.** §2's fonts and all three parts of §3 in
  [`docs/layout-review-backlog.md`](docs/layout-review-backlog.md) are closed,
  which leaves ONE open item in that document (§7, the main menu) plus two named
  halves.
  **The 22 off-scale font literals are snapped.** The migration left them alone on
  purpose — naming a size that has no step means CHANGING it, and a restyle does
  not belong inside a rename — so they came out as a separate, deliberate pass:
  `17` → `FONT_HEAD` (eleven uses, eight of them `SettingsModal` section headings,
  a heading size onto the heading step), `21` and `24` → `FONT_TITLE_LG` (all nine
  are titles; 24 sat equidistant between 22 and 26, so the tie went to the step
  whose comment says "a screen's title"), `30` and `34` → `FONT_HERO`.
  **Fit was checked rather than assumed**, because five of these got BIGGER:
  `SettingsModal` already scrolls by design — 1816px of content in a 624px view —
  so +8px across eight headings changes nothing there, and `RunOverScreen` still
  fits with no overflow at all. The biggest single move was its verdict coming down
  6px, and at 28 it is still comfortably the largest thing on its screen.
  `Collection`'s title was the clearest case of drift rather than decision: it was
  the only 30 in the project, on a screen whose siblings all title at 20 or 22, and
  it now matches the tier board's. **`OFF_SCALE_FONTS` is an empty dict** — kept
  rather than deleted, as the valve for the next size that genuinely cannot be
  named.
  **The owned tick came off the cover art.** It was inset into every cover's
  top-left: the one piece of state a cell carries, drawn over the one thing that
  identifies the game, 865 times. The thing worth knowing before moving it is that
  it is not decoration — it is a Button, and on the player's own list it is the
  fastest way to mark a game owned without opening its page. So it moved rather
  than went: it sits on the stat line under the cover now, beside the ⚔ / 👑
  counts, which frees the art and keeps the click. The ticks still read as a column
  down the grid, because every cell is the same width and the row is centred, and
  `_game_cell_height` counts that row at the taller of tick-or-text so a cell
  cannot clip its own last line.
  **The grid's gutters are a frame now instead of a gap.** The covers are 4:3,
  square and tall in roughly equal measure, and the grid read as ragged — but the
  stated cause was not quite right, and checking it first changed the fix. The
  covers were ALREADY letterboxed into a fixed 3:4 box, so nothing was overflowing;
  what made each one look like a different shape floating in a different amount of
  nothing was that the leftover around it was the cell's own background. A plate
  behind the art, a little lighter than the cell, turns that leftover into a
  deliberate surround: every cell now shows the same rectangle whatever shape its
  cover is. Cropping to a common ratio was the alternative and was rejected — it
  cuts the edges off non-3:4 art, and some of the 865 covers carry their title
  there. Nothing is cropped and nothing is scaled up.

- **Five small layout fixes off the backlog, each measured before and after
  rather than eyeballed.** §4, §5 and §8 of
  [`docs/layout-review-backlog.md`](docs/layout-review-backlog.md) are closed,
  §3's (a) and §6's fail-loudly half are done. Every number below was read off the
  running screen at 1280x720 with the `verify` skill — which is also how two
  wrong first attempts were caught before they shipped.
  **The tier list's `Unranked` lane lines up.** Its label tile was narrower than
  the six above it and its lane started 17px further left. The doc's diagnosis held
  exactly: a tier's label cell holds a `LineEdit` because a tier can be renamed,
  the tray's holds a plain `Label` because "Unranked" cannot, and the `LineEdit`'s
  larger intrinsic minimum pushed the six past the shared `custom_minimum_size` —
  measured at 72.75px against 55.68, and 55.68 is exactly `LABEL_CELL.x * _scale`
  at the 0.58 the board was fitted to, so the tray was the one sitting on the
  minimum. The fix names the actual cause rather than padding around it: a
  `LineEdit`'s intrinsic width is `minimum_character_width` em-spaces (Godot
  defaults to 4), so overriding that constant to 0 lets the cell be the width the
  const already said. All seven lanes now measure identically, and `_board_height`
  becomes honest as a side effect — it was already fitting the board on the
  assumption of a `LABEL_CELL.x * s` label cell.
  **The tier list says how to get a game onto it.** With nothing rated it was seven
  empty lanes under a subtitle offering three things (click a game, drag it, rename
  a tier) that all need a game to be there already. Rating is opt-in and offered
  from exactly one place, so that board was reachable with no way to learn what
  fills it. The subtitle now becomes `Nothing rated yet` and a line under the tray
  names the way in AND where it lands — both checked against the code rather than
  written from memory: `RateGameModal` is the only entry point, and
  `TierList.ensure_present` puts a freshly-rated game in Unranked rather than in a
  tier. `EMPTY_NOTE_H` is counted by `_board_height`, because a height the fit does
  not know about is a height the board overflows by.
  **The character picker's three nits.** Row 1 of the roster measured 137px against
  122 for rows 2 and 3, because one name wraps to two lines, `TILE_SIZE` is a
  minimum rather than a fixed size, and a `GridContainer` row is as tall as its
  tallest cell. It is levelled after layout now (`_equalise_tiles`) — and that is
  the second attempt twice over: `line height × 2` came up 7px short, and so did
  the font's own `get_multiline_string_size`, because a wrapped `Label` also
  carries the theme's line spacing, which font metrics do not report. Measuring the
  laid-out tiles cannot be wrong that way, and it keeps working if the roster, the
  font or the tile width change. The detail panel's void measured 144px, not the
  ~180 the doc guessed, and the cause was a mismatch rather than an oversight:
  `right` was already `SHRINK_CENTER` while `left` was `SHRINK_BEGIN`, so the
  portrait hung from the top, the facts floated at the middle, and the slack pooled
  under the portrait — both are centred now, checked against the whole roster first
  because nothing on that panel scrolls and centring an overflow clips both ends
  (the tallest hero leaves 124px). And `🎲 Random` now sits beside `Confirm` at
  478px closer than it was, with `Cancel` alone on the left: that is what the dice
  button's own comment already argued for — "the one button on the screen that
  starts a run without the Confirm beside it" — and what the layout contradicted.
  **The Collection's grid says when there is more below.** The second row of covers
  was cut flat at the panel edge, and the only thing saying otherwise was a slim
  scrollbar stripe, on the second-most-used screen in the game. There is now a 26px
  band of the panel's own colour under the last visible row, up only while there IS
  more below and stood down at the bottom of the list. It is a SIBLING of the
  ScrollContainer rather than a child — a child scrolls with the content and slides
  away exactly when it is needed — so the two are stacked in a plain Control by
  anchors. Widening the scrollbars instead was the other option and was rejected:
  the theme dresses every scrollbar in the game, and a fatter one eats content
  width on screens fitted to 720p with single digits to spare.
  **The main menu's styling fails loudly.** `_style_menu` reached four nodes with
  `get_node_or_null` down hardcoded paths behind `is` checks, so renaming or moving
  one in the editor did not break the menu — it silently stopped styling it and the
  screen came up in raw `.tscn` colours with nothing said. All four are
  `%UniqueName` now, which does not care where the node sits and raises if it is
  genuinely gone. `StartRunBtn` was the tell that this was the right shape: it
  already had a unique name and was already reached as `%StartRunBtn` eleven lines
  above, while `_style_menu` walked a four-deep path to the same node. The larger
  half of §6 stays open — the scene still authors colours that the code overwrites,
  so the editor preview shows colours no player ever sees.

- **Every font size in the project now comes from the type scale, and the tier
  list's palette is a decided question rather than an open one.** Two items off
  [`docs/layout-review-backlog.md`](docs/layout-review-backlog.md) — §2's font
  half, finished, and §1, closed without a code change.
  **259 bare integers became named steps across 38 files.** `UITheme`'s type
  scale (`FONT_MICRO` … `FONT_HERO`) had been adopted by nine run screens and the
  other ~38 still typed their sizes at the call site: 281 literals, 86 of them
  `12`, 52 `11`, 39 `13`. The pass was **value-preserving by construction** —
  each integer was mapped to the token that holds exactly that integer, which was
  itself checked against `UITheme.gd` before anything was written, and then the
  whole diff was read back with the tokens substituted for their values to prove
  all 265 changed lines round-trip **byte-identical** to the originals. So this
  moved no pixel, and did not need a re-fit of anything. It also caught three
  files that set a font size only through a parameter (`LootDropModal`,
  `PostCombatScreen`, `UITheme` itself) and three call sites handing a helper a
  bare number, which a search for literals alone would have walked past.
  **`test_design_tokens.gd` now has a list per axis, because the two axes are not
  the same job.** Fonts and gaps shared one `MIGRATED` array, and that array
  could not express the state the project is actually in: naming a font size is a
  free rename, while several gaps on the run screens are load-bearing to the
  pixel against the 720p budget and have to be read one at a time. Adding a file
  to the single list to lock in its fonts would have demanded its gaps in the same
  commit. There are now `MIGRATED_FONTS` (all 50 screens that set a size in code)
  and `MIGRATED_GAPS` (the original nine), with `OFF_SCALE_FONTS` /
  `OFF_SCALE_GAPS` likewise split — the old combined allowlist turned out to sort
  cleanly, since `24` was a font in two files and every other exception was a gap,
  so a font exception had been quietly punching a hole in the gap check.
  **The font list is asserted complete**, which is the hole the per-file design
  had: the check only ever looked where it was told to, so a new screen shipping
  bare integers passed by not being listed. A walk of `scripts/` now fails if
  anything setting a font size is missing from `MIGRATED_FONTS` — and it earned
  its keep immediately, by finding the three parameter-only files above.
  **Five sizes were deliberately NOT named**, because naming them would mean
  changing them and a restyle does not belong inside a rename: `17` (eleven uses,
  eight of them `SettingsModal` section headings, against a `FONT_HEAD` of 18),
  `24` (seven titles), `21` (two), `30` (`Collection`'s title, where every other
  screen's is 20 or 22) and `34` (`RunOverScreen`'s verdict). They sit in
  `OFF_SCALE_FONTS` with the reason, and the backlog carries them as the open
  question with the numbers worked out — which is the second thing this kind of
  pass is for: a value nobody chose only becomes visible once the rest are named.
  **§1, the tier list's palette, is decided: keep it.** `TIER_COLORS` is the stock
  tiermaker ramp in a game with a warm ember-and-parchment palette, which is real,
  but S/A/B/C/D/F is legible *because* it is the ramp everyone else uses — the
  borrowed look is the feature, and six warm tones buy consistency on a screen
  outside the run at the price of six tiers that are harder to tell apart. The
  item stays in the doc with that reasoning rather than being deleted, so it does
  not get asked a third time; the one version worth reopening (pull the six
  slightly toward the palette, keep the hue order) is written down there.

- **The run's `☰ Menu` reaches the screens that used to need quitting it, and it
  is three named groups instead of a list.** It was four entries under one
  unlabelled rule — Save / New run, then Main menu / Exit — which is fine for
  four and falls apart at eight. The compendium, the tier board and the manual
  were reachable only from the MAIN MENU, so "what does this item do", "have I met
  this enemy" and "how does this actually work" were questions you had to abandon
  a run to answer. Settings came along for the same reason: F11 already worked
  mid-run, so the rest of that panel may as well.
  The groups are ordered by what the entry does to the run, nearest-first —
  **Information** (changes nothing, and the group you open mid-decision), **This run**
  (Save, New run), **Game** (Settings, Main menu, Exit, last and furthest from the
  cursor because both doors out are in it). Each heading is a *labelled*
  `add_separator`, which is what turns a list of eight into three lists of three.
  All four screens go on a layer **above** the pinned header
  (`_open_full_screen`): each replaces the run rather than sitting over it, and
  the bar floats over everything on the page including their own Close button. The
  tier board used to answer that by standing the bar *down* while it was up; going
  over it instead is what the Atlas and the verdict already do, and it is one less
  piece of state to get wrong.
  **The popup is on the palette and hangs from its own button.** `make_theme`
  dressed Button, CheckBox, Panel, Label, LineEdit, OptionButton, the separators
  and the scrollbars, and never touched `PopupMenu` — so the menu came up as
  Godot's stock dropdown, a flat slab with a blue selection bar and a
  grey-on-grey heading, on a page of warm brown panels. And `MenuButton` drops
  its popup below and LEFT-aligned by default, while `☰ Menu` is hard against
  the right edge of the canvas: it overflowed, was clamped flush against the edge
  with no margin, and started ~50px to the left of the button that opened it. It
  is right-aligned to the button and clamped inside the canvas now, measured in
  `about_to_popup` off `get_contents_minimum_size` — the popup's own `size` is a
  stale 0 until it has been laid out once.
  **Every dropdown in the project comes with it.** There are thirteen
  `OptionButton`s across six screens — the Collection's type and record filters,
  the Atlas's mode and region pickers, Custom Run's four filter columns, the Dash
  panel's type filter and Settings' display, window-size and audio lists — and
  every one is a bare `OptionButton.new()` that takes the theme, so they all
  moved together. `test_design_tokens.gd` scans their source and fails a screen
  that reaches for its own stylebox or font colour; a font SIZE stays a legitimate
  per-screen choice (the Dash filter sits on the 720p-budgeted page).
  **A dropdown marks its selection and nothing else.** Godot's stock pair is
  drawn for a light theme — the same reason the CheckBox icons were replaced —
  so on these panels the ticked mark was a pale ring and the UNTICKED one a faint
  dark square: every row of every list wore a smudge and the selected one barely
  stood out. Chosen is a solid accent dot now (`UITheme.popup_mark`), unchosen is
  empty.

  *Correction to the entry as first written:* it claimed the theme did not reach
  `OptionButton` popups. It does, and always did once the `PopupMenu` entry
  existed — the pixel under one of those popups is exactly `UITheme.PANEL`. The
  "gap" was a misread of a screenshot; small dark panels are hard to judge by eye
  and the right tool was sampling the rendered pixel, which is what settled it.

- **The run's header carries no title.** "Roguelike-like" in 20px gold sat
  between the road walked and the buttons — about 180px of the one row in the game
  that never leaves the screen, spent naming the game the player already has open.
  It had been moved out of the left corner once already to make room for Health,
  with the note that this "is also the honest ranking of the two"; this is the end
  of that argument. The road strip is `EXPAND_FILL` and takes the width without
  anything else moving, which is what it wanted — it is clipped, and past
  `STRIP_MAX_STOPS` it drops its oldest stops behind an ellipsis.

- **`UITheme` has a type scale and a spacing scale, and the z-order is one list.**
  It had a thorough colour system — eleven semantic colours, rarity, type and
  class ramps, `chip()`, `action_button()`, `panel_box()` — and nothing at all for
  the other two axes, so every font size and every gap in the game was an integer
  typed at its call site. The count: **25 distinct font sizes** (105 uses of `12`,
  71 of `11`, 62 of `13` — three sizes doing one job, with nothing to say which is
  which) and ~20 distinct separations. That is also why the 720p fit work keeps
  being expensive: "give this column 26px back" means auditing eight numbers by
  hand and writing a comment explaining each.
  **The values did not change.** The scale names the values already in use, so
  nothing moved, nothing needed re-fitting and the fit tests stayed green. The
  nine run screens are migrated (129 font sizes, 88 gaps); everything else adopts
  it as it is next touched, and `test_design_tokens.gd` reads the source to say so
  — the same trick `test_display_settings.gd` uses for glyph coverage. The gaps
  that are deliberately off-scale are listed there with their reason: they are
  load-bearing to the pixel on a page fitted to 720p with single digits to spare,
  and snapping one to the nearest step is exactly the change that puts the
  overworld behind a scrollbar.
  The **z-order** is `UITheme.Layer`. Eleven CanvasLayer numbers spread across ten
  files described one global invariant that could only be checked by grepping for
  it, with the README's prose the only place the order was written down — and it
  had already cost two bugs (the map above the haul screen, the start screen's own
  popups below it). The list is ordered bottom to top and a test walks it.
  **Modals are on the theme's own surface**: `ModalScaffold.PANEL_BG` was
  `Color(0.10, 0.08, 0.12)`, a cool purple-black, on top of a game whose every
  other surface is `#251f18` warm brown. The Collection's pane was a third
  (`0.06, 0.06, 0.09`). Both are `UITheme.PANEL` now.

- **The detail pane earns its width instead of reserving it.** The Collection and
  the tier list both mounted theirs OPEN and EMPTY, holding 380px and 306px of the
  page for a label reading "Select an entry to view details" — against a click
  that had not happened yet. On the Games tab that is the difference between five
  columns and **eight** while you scan 865 covers, which is the tab's whole job.
  The pane is closed until something is picked and carries a `✕` to put it away
  again; the grid is an `HFlowContainer` and the tier board measures the scroll
  region beside it, so both take the width back by themselves. One change covers
  all eight Collection tabs, because every one is built by `_grid_and_detail`.

- **The star chart's route is the only ember on it.** `COL_EDGE_CROSS` was
  `Color(1.0, 0.541, 0.235, 0.13)` — which is `UITheme.ACCENT` at 13% — while the
  route ahead is `COL_TRAIL`, ember at 95%. Same hue. One link at 13% is faint,
  but there are ~1250 of them and they overlap: they sum into an orange haze that
  the one line the player is following has to be picked out of, and the cased-line
  treatment was carrying that fight alone. The ambient links give up the hue
  rather than the route giving up its own — desaturated to a parchment neutral at
  6%, with plain influence links down from 20% to 13% and sequel links from 42% to
  26%. The legend key went from an 11px ring with a 2px rim to 14px with 3px:
  it carries five genre colours and three of the five read as the same dark circle
  at the old size, which made the key that explains the sky the least legible
  thing on it.

- **The run owns what it opens.** `_open_route_map` built the map, handed it to
  its caller and kept no reference — so it was the one screen the overworld raised
  that it could not take back, which meant it outlived the state it was drawn
  from: the ladder is routed from where the run STANDS, and the run moves
  underneath it. It is held now and closed wherever the road changes (travelling,
  reporting a game, a new run), so the map on screen is always a map of the run on
  screen — and the haul screen, which opens on a layer below it, is no longer
  opened underneath it. Opening a second map no longer strands the first. An
  offered game's card goes the same way: `New run` used to drop a fresh run behind
  a popup describing a game off the old offering.

- **The choice of road is its own screen, and the Amulet is what it is about.**
  The opening choice was `Phase.START_SELECT` drawn into the overworld's left
  column, and the page it borrowed is built for a run that has started. At the
  moment of the run's first decision the right-hand half was an empty 4×4 board
  with a hero standing on no run, `EXTRA TURNS 0`, `no route to the Amulet` and a
  Push / Bomb toolbar that could not be pressed — about 600×560 of furniture that
  could be neither read nor used. The left half, meanwhile, did not fit: heading,
  cards, hover line, verb chips and the standing checklist measured **647–675px of
  the 630** a 720p window leaves, so the first screen of every run opened behind a
  scrollbar with its last line sliced in half. And the Amulet — the thing both
  roads end on, and the whole of what makes one road different from another — was
  the opening clause of a wrapped sentence above two covers.
  `StartPicker` is that screen now. The Amulet's art and name are the banner
  across the top; each road is a card with its cover, its distance, the enemy
  standing on it and its goal, and its own `→ Optimal Path` and `⚙ Details`.
  Click a road to select it and **Begin** to take it — preview-then-commit, the
  same shape as `CharacterPicker`, because a card that commits on the first click
  cannot be read before it is answered.
  **The run is still rolled by `Overworld2.start_run`**, which raises the screen
  over its own hidden page: the reset that decides the seed has to happen before
  the map is drawn from it, so booting the run from a menu screen would mean
  either rolling the graph twice or putting run-boot somewhere with no business
  doing it. The screen reports an index; `choose_start` is still the one door in,
  so a road taken by a player and one taken by a test leave the page identical.
  The heading also **counts** the roads instead of asserting a number — it said
  "three genres" for as long as `RunGraph.NUM_START_OPTIONS` has been 2.

- **`🗺 Map` and `→ Optimal Path` are two buttons, two destinations, two names.**
  Three buttons on the old start panel said `Map`, for two different things: the
  header's and the offering heading's both called `open_map` and raised the whole
  865-star Atlas, while the per-card ones opened the ladder. The chart is the
  **Map** and it is the header's, open from anywhere including mid-game; the
  ladder is the **Optimal Path** — `Overworld2.open_optimal_path`, the per-road
  buttons on the start screen, and `RunMapModal`'s own title, which stopped
  calling itself `Map to the Amulet` because it is not a map of anything, it is
  one shortest road drawn rung by rung.

- **The toasts moved to the foot of the screen.** The stack was anchored
  top-right at `offset_top = 56`, which on the one screen this game spends its run
  on is exactly where the battlefield's pressure bar sits — so every drop, pickup
  and arrival painted over `EXTRA TURNS`, the distance to the Amulet and the
  board's size and tier. (The loot toggle had already been moved out from under
  this same stack; the pressure bar simply inherited the spot.) They pile up from
  the bottom edge now, centred, newest against the foot — the least dense band in
  every phase — and the overworld publishes the `🛒 Shop ↓` pointer's height to
  them so the two cannot share it.

- **The screens that fit are measured, including the one that never was.**
  `test_screens_fit.gd` skips ScrollContainers with their contents, which is right
  for a long list and is why it could never see the overworld's page; and
  `test_overworld2.gd::_assert_fits` only ever runs *after* `choose_start`. So the
  opening screen fell between the two guards and overflowed for as long as it
  existed. It is measured now, over six re-rolls — its height rides on how a run's
  game names and goal sentences happen to wrap — along with the optimal path and
  the road card it can open over itself.

- **Rating a game and putting it in a tier are two presses now, and the second one
  is a button.** Scoring a game out of 10 used to open the tier list on submit,
  from the select screen — which meant "record what I thought of it" and "decide
  where it sits" were one gesture you could not take half of, and the haul screen
  had to opt OUT of the board entirely (a full-screen tier list over a haul the
  player has not finished taking). `RateGameModal` grew a second way out:
  **Confirm** saves the score and leaves you where you were, **★ Rank it on the
  tier list** saves the same score and opens the board **on that game** — its card
  already open, with "Scored. Now pick its tier" at the top of it and the Move-to
  buttons under it. Both press the same `submitted` signal and the difference is
  `wants_ranking()`, so the tier list's own editor — already looking at the board —
  needed no wiring at all. The prompt is still opt-in and still never pops itself
  up. The call-out asks the LIVE tier rather than a flag, so it goes away by itself
  when the game is placed, including when it is placed by a drag.

- **A 🎲 Random button on character select.** It rolls into the same `select` a
  tile click goes through, so the portrait, the facts and the Confirm label all
  come up as if the hero had been picked by hand — and stops there. It never
  starts the run: Confirm is still the only thing that does, which is what leaves
  room to look at what you got and roll again. It will not land on the hero already
  showing while the roster has another to offer (a die that can land on what you
  are looking at reads as a button that did nothing), and it is disabled outright on
  a one-hero roster.

- **The OBS route map is drawn at a fixed stage and scaled into the source, which
  is what makes it the one source you can zoom.** The ladder was solved into the
  *source's own* pixels — right for a panel in a column, wrong for the map: a
  480-wide browser source drew a 480-wide ladder, and cranking that source up in
  OBS then enlarged 480 pixels of cover and type. The map now lays out on a
  **2560 × 1440 stage** whatever the source is, and one transform scales the whole
  stage to fit — so a source of that size renders 1:1, a smaller one shows the
  whole map scaled down (never a crop), and scaling the scene item in OBS has the
  pixels already there. The stage is `--stage-w` / `--stage-h` on
  `#overlay.only-map > .map`, overridable from your own `custom.css`. The rung's
  legibility floor and ceiling became fractions of the stage rather than pixel
  constants for the same reason ("smallest a cover may be drawn" is a claim about
  the picture), and both work out to exactly the old numbers on a 1080-tall stage.

  **`check_overlay.js` could not have caught the old behaviour**, and now can: its
  growth check ("materially bigger at 1920 than at 640") is satisfied *by* solving
  into the source, so what separates the two is the **layout** size — the stage's
  box and the rung inside it must come out identical at both source sizes, with
  only the transform between them. Four checks say so, including that nothing
  overflows the source. One existing check had to change with it: the rung name's
  growth is now measured on the drawn rect, because `getComputedStyle().fontSize`
  is a layout value the stage's transform is not part of.

- **Censer and Fanny Pack work.** Both arrived in the `items` sheet with a
  Description and an **empty Effect cell**, which generates a `.tres` with no
  triggers and no flags on it — the relic is in the pool, is drawn, is described,
  and does nothing. Same hole `_items2_gasoline_infusion_rack_setup.py` filled for
  the three before them, and each needed one new word
  (`tools/_items2_censer_fanny_pack_setup.py`):

  **`front_column_slow`** (Censer) — every body in the **front column** sits out
  one of the extra turns the road hands the board at a report (§7.4). It touches
  that column and no other on purpose: a body further back spends its turns
  *walking*, so draining one there would only slow the approach, while in the front
  line a turn is a hit — armour that is worth nothing while the front line is empty
  and most when it is full. Read off each body's **live** column inside the turn
  loop rather than off a set built before it, because the loop MOVES bodies: a body
  that steps up mid-resolve is held off on the turn it arrives. Stacks like
  `grid_grow`. The turns a lost run buys the board (§3.2) are untouched — those you
  paid for by failing, and "Extra Turns" names the road's.

  **`drop_loot N`** (Fanny Pack) — `gain_loot`'s other half: pieces rolled onto the
  **battlefield floor** instead of into the pack, on the same terms as loot a
  defeated body leaves. That difference is the item: paying into the pack on every
  hit is flat income, while a piece on a random free square turns being hit into a
  reason to walk somewhere. `GameLoop2.drop_loot_anywhere` picks the square at
  random rather than the nearest free one — a drop from a defeat is a fact about
  the square a body fell in, and this one has no such square, so laying it at the
  front of the board every time would make it a free pickup. A full floor pays
  nothing rather than stacking two pieces on a cell. Fanny Pack's other halves
  already existed: `health_lost` (Health actually lost, never a swing the shields
  ate) and the ordinary `N% chance` gate.

- **Four games and seven connections ported out of the workbook — and one of the
  seven only exists because `check_map_sync.py` noticed it was missing.**
  `tools/Roguelikes.xlsx` gained Sparklite, Wanderburg, Handmancers and Dragon
  Quest Heroes: Torneko's Mystery Dungeon Classic HD, taking `data/games/` to
  **865 games and 1253 connections**. The port itself is just
  `tools/import-games-godot.py` and the atlas re-bake it triggers: every
  connection name resolved, all four covers resolved out of `images2.0/games/`,
  and `atlas_layout`, `_c6` and `_c12` moved with the new stars while `_owned`
  and `_downloaded` did not, since none of the four is marked Owned.

  **The DQ Heroes cover arrived as `...-toronekos-...`**, the letters of "Torneko"
  transposed, with the sheet's File column spelling it the same way — so the two
  agreed, `find_cover` resolved it, and nothing anywhere complained. Agreeing on a
  typo still puts it in every path in the repo, next to three neighbouring Torneko
  games that spell it right. Renamed on both sides
  (`tools/_games_dq_heroes_file_typo.py`), which had to go through
  `replace_cells` rather than `write_grid`: the `games` sheet carries **1711
  formula cells** (`Connected?` and `Influencer?` on all 865 rows), and
  regenerating its cell data from values would replace every one of them with its
  last cached result. `read_grid` refuses the sheet for that reason, so the
  verify-read is openpyxl — reading is what every generator does; it is SAVING
  with openpyxl that drops the charts.

  **The interesting one is Handmancers, which imported as an ORPHAN.** It came in
  with a cover, a Steam page, a `games` row and a node drawn on
  `Roguelikes.drawio` with an edge from Slay the Spire — but its `connections`
  row was left part-authored: row 1254 carried the Source URL and nothing else,
  so the importer skipped it (both name cells empty, exactly as designed) and the
  game landed in the catalogue with no edges in either direction. Nothing about
  that is loud. 82 of the 865 games are orphans and that is legal, `RunGraph`
  prunes to the main component, and a game no run can route to looks identical to
  a game the sheet simply has no evidence for yet.

  **What said so was the map.** `check_map_sync.py` exists because the drawio and
  the sheet drift in both directions, and it reported the drift in the direction
  that matters: `[influence] Slay the Spire (2017) -> Handmancers (2026)` drawn on
  the map, missing from the sheet. The intent was on the map the whole time; only
  the three cells were empty. `tools/_connections_handmancers_setup.py` fills them
  in (through `_xlsx_surgery`, so the eight charts survive — verified: 178 zip
  entries in the same order, only `sheet2.xml` and its table rewritten), and the
  two drifts still listed are the pre-existing ones, neither touching a new game.

  **The lesson is about the shape of the failure, not the row.** A part-authored
  connections row is silent by construction at every layer downstream of it, and
  the only thing in the repo positioned to see it is the checker that compares
  the sheet against a *second* hand-maintained source. Run `check_map_sync.py`
  after adding games, not just `check_data_sync.py` — the latter proved `data/`
  matched the sheet perfectly, which it did, while the sheet was the thing that
  was wrong.

- **`backdrop-filter` never worked in OBS, so every contrast number this overlay
  has ever had was measured in an environment no stream is in.** Found because a
  streamer said the transparency worked when they double-clicked the page and not
  in OBS — the same shape as the missing covers a few entries down, and the same
  cause: the thing that makes a browser source a browser source.

  **An OBS browser source renders to a transparent texture** and OBS composites
  the scene behind it afterwards. There is nothing behind a card *inside* the
  page, so there is nothing for `backdrop-filter` to filter. Measured: screenshot
  with `omitBackground` and the card pixels come back at alpha 0.122 against a
  `--card-bg` of 0.12 — the filter contributed exactly nothing. It only ever
  darkened the white page behind a double-clicked `overlay.html`.

  **Which is where all the numbers came from.** The 4.73 quoted in three
  documents and the 4.96 that replaced it both set the "capture" as
  `document.body.background`, i.e. inside the page. Composited the way OBS does
  it, that 4.96 page scores **3.00** and the old 0.45 "glass" scores **3.90**.
  The design has been below AA on every real stream it has run on while looking
  correct on every desk it was checked from — and the streamer's original
  complaint that the old card was "jarring" was them seeing the truth: a flat 45%
  brown tint, because the frosting only existed in preview.

  **The filter is gone rather than kept as decoration.** A declaration that does
  nothing where the page runs and something where it is previewed is precisely
  how this survived two redesigns; the `@supports` fallback guarding it goes too,
  since nothing leans on it any more and an unreachable branch is one nobody
  maintains. Legibility is carried by three things that behave identically in
  both places: the card's **alpha** (0.30, swept against the sampler — 0.25 lands
  at 4.2, 0.20 at 3.9), the **halo** of hard dark shadows on every glyph, and
  **one real scrim** on the cost line, which the sampler identified as the single
  element the halo could not carry (4.41 while everything else cleared). 70% of
  the capture now survives, against the 55% the old glass really gave.

  **`check_overlay.js` composites the way OBS does**: `omitBackground` screenshot,
  composited over dark/mid/bright *outside* the page, then glyph and ground split
  by luminance. Worst text **4.62:1** against an AA bar of 4.5. It also asserts
  `backdrop-filter` stays `none`, so re-adding one fails there rather than looking
  right on somebody's desk.

- **The overlay is a 380px column you can see the game through, and the checklist
  is readable across a room again.**

  **The cards are barely there.** 0.12 alpha over a backdrop filter dimming by
  half, so **44% of the capture survives** where the old glass let 17% through.
  The panel reads as a tint over somebody's gameplay rather than a slab on top of
  it.

  **The alpha was never the see-through lever, and that took measuring to find.**
  `brightness()` in the backdrop filter is: at the old 0.45/0.30, dropping the
  alpha all the way to 0.15 while holding the brightness only reached 26%,
  because the filter had already thrown away 70% of the picture before the card
  painted anything. Every "make it more see-through" edit that only touches the
  alpha is moving the small number.

  **What pays for it is a halo on every glyph**, and that retires the way this
  page was measured. A WCAG ratio against the composited card scores today's page
  at 2.6 while it looks fine, because it measures the text against a ground the
  text is no longer read against. `check_overlay.js` renders the page over a
  dark, a mid and a bright capture and **samples the real pixels**, splitting each
  line of text into glyph and ground by luminance — a minimal PNG decoder and a
  percentile split, both in the file. Worst text on the page: **4.96:1** against
  an AA bar of 4.5, and the brightness was swept against that number rather than
  chosen (0.55 → 4.63, 0.70 → 3.79). The sampler found two things by measurement
  that no one had seen by eye: the 12px uppercase labels needed weight 600 to give
  the halo any stroke to sit on, and `--faint` had to come up to #cfc8bd.

  **The 4.73 the docs quoted in three places was stale.** Recomputing the old
  model over today's palette gives 4.66 for the worst text colour. (The lowest
  token of any kind was `--unbeaten` at 4.06 — but that one is a border on the
  road's thumbnails and never text, so the 4.5 text bar never applied to it.)
  Sampled numbers fail loudly; computed ones sit in a document being wrong.

  **380 wide, 15px checklist text.** The column gives the game 60px back and the
  rows go back up from the 13px the density pass had taken them to — a row you
  cannot read across a room is not a row. Art tracks it to 24px, the tick to 15.
  Below **~350** the headline stops being two columns and stacks again: at 380
  each half has ~155px for its title, and 40px less than that is one word and an
  ellipsis on both sides. The destination's label is `nowrap` now — at 380 it
  wrapped and pushed that half's cover 13px below the other, which is two columns
  that no longer read as a pair.

  Heights, scene layouts and source sizes are all re-measured: the default source
  is **380 × 640**. `--card-bg`, `--card-blur`, `--goal-text`, `--goal-art` and
  `--goal-height` are all `custom.css` knobs, and the contrast check is the thing
  to run after touching any of them.

- **The overlay's run card is a third shorter, and the checklist has a source of
  its own.** The page came down from 608px to 477 on a heavy run, and `#top` —
  the run card — from 258 to 187.

  **The headline is two columns on one line.** The game in play and the game the
  run is for, each with its cover to the left of its name, each under its own
  label: CURRENT GAME, and "3 games to Amulet". It was two stacked rows, and the
  destination's row spent its own rule and padding, an arrow and the words "to
  the Amulet" explaining a number that had nothing above it. §9 had argued two
  columns could not fit — 440px less the covers and the hop count leaves ~224 to
  split between two real titles — and three changes paid for it: the hop count
  left the line to become the destination's label, the covers came down (46×62 →
  38×51, the Amulet's 22×30 → 30×40), and both titles clamp to two lines so the
  halves bound each other. The truncation the old reasoning warned about is real
  and accepted; what it buys is 71px off `#top`, which is what lets the road into
  a scene column at full camera size.

  **The cost line is a label and two numbers.** `On next loss  −2 Shields, −12
  Health`, or `N/A` when nothing lands. It was a sentence, which read better and
  wrapped to a second line on a busy board — at the top of the card, where a
  height that changes is a page that moves under a viewer who looked up for two
  seconds. The lethal badge says "Death" rather than THIS KILLS YOU. What goes
  with it is the quiet count ("nothing reaches you for at least 2 more lost
  runs"): `threat.turns_away` is still computed, still measured against each
  body's own reach, still a floor, and still in the payload — it is one line of
  `overlay.js` for anyone who wants it back.

  **The checklist got denser and shorter.** 5px of row padding to 3, 14px text to
  13, 26px art to 22 — about 8px off every row — and the scroller's ceiling from
  320 to 260 to match, which fits about the same nine rows in less height. All
  three are variables now (`--goal-height`, `--goal-text`, `--goal-art`), because
  "how much checklist fits" is the question this page gets asked most and
  `custom.css` is the seam for answering it.

  **`overlay.html#goals` is the checklist and nothing else.** It differs from
  `#bottom` by the ticker alone, which is the whole point: the ticker is pinned to
  the bottom of the browser SOURCE and grows upward, so on a source sized to the
  checklist a burst of toasts lands on the checklist. Fine on the full column
  where they float over slack; wrong on a source that is the list. `check_overlay.js`
  measures the new view alongside the others, and the README's height tables,
  scene layouts and source sizes are all re-measured (the default source is 440 ×
  620 now, not 850).

  The settings screen's OBS hint said 440 × 1000 against a page that has not been
  that shape for two redesigns; it now names the real size, says to leave the
  scene item at 100%, and points at `#goals` and `#road`.

- **The stream overlay's art was invisible in OBS, and only in OBS.** Every
  picture — the two headline covers, the hero, the shields, every checklist row's
  face, the whole road — drew nothing in the one place the overlay is ever used.
  The text beside them was perfect, which is what made it look like an art bug
  rather than a URL one.

  **The covers travelled as absolute `file:///…` URLs and `state.js` did not.**
  That asymmetry is the entire bug. `overlay.js` pulls `state.js` as a *sibling*,
  and a relative URL resolves against whatever base the browser handed the
  document — so the state always arrived. The art was written as a full path at
  wherever the picture lay, and Chromium treats an absolute `file://` URL as a
  **local resource load**, which it refuses from any document that is not itself
  `file://`. OBS does not serve a local page as a `file://` document. Nothing
  could see this: double-clicking `overlay.html` to check makes it one, so the
  page was perfect on every desk it was ever tested on.

  **The art travels the way the state does now.** `ObsCompanion._stage()` copies
  each picture into `user://obs/covers/` beside the page and the payload carries
  `covers/<hash>-<name>` — no scheme, no absolute path, nothing for a browser to
  refuse. Staging used to be the packed-build branch only, with a source run
  pointed at `res://` where it lay; it is now the one path both builds take, which
  is also how a dev machine came to be testing what a streamer actually runs. A
  full run stages 135 files, 33 MB. The hash prefix that kept the thirty-three
  duplicate basenames apart is unchanged, and `_file_url` is gone with the
  Windows drive-letter hazard it existed to dodge — a relative URL has no drive
  letter to escape.

  **Both test harnesses were pinning the broken shape.** `test_obs_companion.gd`
  asserted every art url `begins_with("file://")` in five places, and
  `check_overlay.js` built its fixture from absolute paths and loaded the page
  over `file://` — between them they reproduced the working double-click case
  exactly. The GUT assertions now go through `_assert_page_local`, and
  `check_overlay.js` serves the same fixture **over http** and asks every `<img>`
  whether it decoded. Run against the old URLs that check fails 39 pictures out
  of 39, with the files sitting right beside the page.

- **Six passes over the screens, and four of them are about a line or a click
  that was costing more than it was worth.**

  **The pace row goes silent when there is nothing to warn about.** A card that
  leaves the board taking no extra turns after the game used to spend a line
  saying so — "Reporting a game costs no turns there", "Still no extra turns",
  and even "Enemies slow down — no extra turns" when backing off is what bought
  the zero. A pace row is a WARNING, and a warning about nothing is a wasted
  line. `turn_note` and `_start_pace_note` return an empty text instead, which
  draws no row, so seeing one at all now means the same thing every time: this
  game hands the enemies turns when you report it. The number is still on the
  note, so nothing that reads it had to change.

  **★ Rate this game moved to where people actually look.** It sat in a corner
  of the haul screen's header, beside the cover and the name — the right place
  by "put it next to the thing it is about", and the wrong one by the only test
  that matters: nobody found it. It is in the FOOTER now, immediately left of
  the Go to Event / Go to Shop button every player presses to leave. Left of it
  and never focused: leaving is still the default action and a rating is still
  optional.

  **The Dash panel got the controls a list wants.** A Dash is not three cards,
  it is a menu — a hub has twenty connections — and `_offered_ids` has said so
  in a comment for as long as it has sorted them A-Z. It now carries a search
  box, a type filter and three sort orders, the Collection's own controls. The
  one worth naming is **Closest to Amulet**: every dash target is one hop away,
  so "how far away" can only mean how much road is LEFT after taking it. Two
  rules keep a filter from becoming a lie — narrowing is not bashing (the
  ordinary offering never reads these fields), and a filter never outlives the
  Dash that set it. A search that matches nothing says the games are still
  there, because an empty strip and a dead end look identical and are opposite
  facts.

  **A use no longer ends on a screen asking you to acknowledge it.** Reading a
  scroll or playing a card is one decision, and it was costing two clicks and a
  full-screen panel drawn OVER the board the piece had just changed — the fire
  it lit, the body it stunned and the square it teleported you to were all
  behind the report describing them. Nothing is lost in the move: every effect
  line was already going to the run log before that screen drew it a second
  time. `_report_outcome` adds only what the log did not carry (Echo Chamber's
  attribution, a wand's charges left) and closes. Two facts get a TOAST rather
  than a log line, because a toast is on screen and the log is not: **what an
  unidentified piece turned out to be** — the case the old screen was really
  built for — and **"nothing happens"** for a piece whose ops all no-opped,
  since silence after a click reads as a click that did not register.

  **The route strip's arrows were eating themselves.** `RouteArrow` drew a flat
  7x10 head at a flat 4px inset, which is fine at the end-of-run screen's 24px
  and falls apart at the header strip's 15: the pads took 8 of the 15, the head
  took the remaining 7, and what drew was a squat triangle with no shaft behind
  it. The head is sized against the arrow now — at most half the span — so there
  is always a line for it to sit on the end of, and the shaft stops where the
  head begins instead of running under it.

  **The enemy hover card has two headers.** It carries two kinds of fact — the
  GOAL you must go and do, and the ABILITIES the body uses on you meanwhile —
  and unlabelled they ran together as one stack of sentences with the ⚠ as the
  only thing separating them. `HoverCard` learned a section header
  (`{"header": …}` among the lines); a body with no abilities grows no Abilities
  header, because an empty section is worse than none, and a header never
  becomes the plain tooltip, which wants the first FACT.

  Verified on screen with the `verify` skill as well as in assertions — the
  arrows at three widths, the Dash bar and its empty state, and both hover
  cards.

- **A game, two connections and three relics off the sheet — and two of the
  relics needed rules the loop had never had.**

  The same straight port as the entry below it: what was added to
  `tools/Roguelikes.xlsx`, run back through the generators the sheet is upstream
  of.

  **The catalog.** **Curse of Pirates** (2026) joins it, with the two connections
  drawn to it — Vampire Survivors and Hades, both off its Steam page. 861 games
  and 1,246 connections, and `tools/check_map_sync.py` agrees `data/games/` is
  level with the sheet: against `Roguelikes.drawio`, the map the game is actually
  drawn on, it is 861 nodes to 861 games with no drift in either direction. The
  Atlas sky is re-baked with it, as it is a pure function of the catalog.

  **All three relics arrived with empty Effect cells**, which generates a .tres
  with no triggers and no flags on it — a relic that is in the pool, is drawn, is
  described, and does nothing. One of them turned out to need nothing new:

  - **Infusion** (Uncommon, Risk of Rain 2): +1 *empty* Max Health every time you
    defeat an enemy. Two halves that already existed put together — `enemy_killed`
    has been a run-scope trigger since Charm of the Vampire and
    `gain_empty_max_hp` since Hollow Heart — so it is a Health pool that grows all
    run and never fills itself, which is what makes it a relic that wants a healer
    beside it.

  The other two are the healer and the arsonist, and each is a rule rather than a
  moment, so each is a flag on `ItemData` rather than a `TriggerBus` signal:

  - **Rejuvenation Rack** (Rare): double the effect of all Healing, on the new
    `heal_multiplier` flag. Read at `GameState.change_hp` — the one choke point
    every gain in the run funnels through, and already where `health_lost` is
    fired from — so a pill, a potion, an event's payment and a relic's report
    payout all double without any of them knowing the Rack exists. The line it
    draws is that **a heal is Health arriving in a container that already
    exists**: the fill that comes WITH a bigger container is not one, so "+2 Max
    Health" still pays 2 and not 4. The four places that widen the pool and then
    fill it now say so out loud with a `HEALTH_SOURCE_MAX_HP_FILL` tag — the one
    `source` ever read on a gain rather than on a loss. Copies multiply rather
    than sum, like Sacred Bark: "double the effect" applied twice is quadruple.
  - **Gasoline** (Common): the square a defeated enemy fell in is left on **Fire**,
    on the new `death_tile` flag. It is the twin of Hot Bombs' `bomb_tile` and
    deliberately not the same field, because the whole item is in where the two
    disagree: a bomb is an escape from a goal, never reaches `GameLoop2._defeat`,
    and so **cannot farm this** — and nothing in `_defeat` had to be written to
    say so. What it lays goes down through `apply_tile` like any other ground, so
    it bites a neighbour standing in the square it lit and annihilates with a mine
    already there for free; a body that fell off the board was never standing
    anywhere and leaves nothing.

  The Rack and Infusion are the two halves of one pool and `test_items2.gd` pins
  them as a pair — the Rack doubles the heal that fills the room Infusion made —
  along with each rule's refusals: damage, a full pool, and the container's own
  fill. `test_tiles_units.gd` pins Gasoline beside Hot Bombs, the bombed body
  included. Hollow Heart's description also picked up the sheet's capitalisation
  fix, which is what regenerating rather than hand-editing gets you.

  Sheet edited with XML surgery (`tools/_items2_gasoline_infusion_rack_setup.py`),
  never openpyxl: all eight charts are byte-identical afterwards.

- **Three games, three connections and two relics off the sheet — and the two
  relics needed hooks the run had never named.**

  A straight port of what was added to `tools/Roguelikes.xlsx`, run back through
  the generators the sheet is upstream of.

  **The catalog.** **Cadence of Hyrule** (2019) and **Order Automatica** (2026)
  join it, with the three connections drawn to them — Crypt of the NecroDancer →
  Cadence of Hyrule as a dev/series line, and Super Auto Pets and Loot Rascals →
  Order Automatica off one interview. Loot Rascals becomes an influencer in the
  process, and Mystery Chronicle: One Way Heroics is now Owned with a launch
  target. **Guntouchables** came across too: it was already in the sheet and had
  never been imported, which is what "regenerate, don't hand-edit" is for. 860
  games and 1,244 connections, and `tools/check_map_sync.py` agrees `data/games/`
  is level with the sheet again. The Atlas sky is re-baked with them, as it is a
  pure function of the catalog.

  **The relics arrived with empty Effect cells**, which generates a .tres with no
  triggers on it — a relic that is drawn, described, and does nothing. Both were
  waiting on a moment the loop had never named:

  - **Dragon Fruit** (Rare, `shop`): +1 Max Health whenever you obtain any amount
    of gold. `TriggerBus.gold_gained` is the mirror of `health_lost` down to where
    it is fired from — `GameState.change_gold`, on what the purse ACTUALLY took,
    so one payout is one event whatever its size. It is deliberately not on
    `set_gold`: the run's opening purse is not gold you obtained, and the number
    an undo puts back is not a payout. It is also the one run hook that can pay in
    its own currency, so `_on_gold_gained` refuses to re-enter — a relic answering
    gold with gold pays once instead of forever.
  - **Lucky Fysh** (Uncommon): +1 Gold whenever you obtain a Card.
    `TriggerBus.card_obtained` is the pickup twin of `card_used`, fired from
    `GameState._note_loot_gained` — the one place that says a piece of loot
    entered the pack, hit by all four takes (the kind-blind grant, the drop
    modal's drag, the floor trade, a named grant) and by nothing else. So a card
    the pack had no room for pays nothing, and a save load, which rebuilds
    `loot_items` directly, never re-pays a run's pickups.

  They chain in one direction — a card pays a coin and the coin pays a point of
  Max Health — and `test_items2.gd` pins that, along with each hook's refusals:
  a spend, a restored number, and the other four kinds of loot.

- **The run graph stopped running a BFS per candidate, and every screen is now
  measured against the canvas it is drawn on.**

  The other half of the same measured pass. Three findings, and two of them turned
  out to be about how easy it is to be confidently wrong.

  **`pick_amulet_and_starts` was scoring one candidate at a time**, and the score
  needs the distances from that candidate — so both of its loops ran a
  whole-catalog BFS per game they looked at. 764 ms with the graph warm, and a
  memo left holding 669 origins and 509,778 distance entries after a single roll,
  growing every run for the life of the process.

  **The obvious inversion does not work, and that is worth writing down.** The
  score only looks at nodes within three hops of the reference, so "one BFS per
  early node instead of one per candidate" looks like the fix. Measured, it is
  **1.29x** — this graph is small-world, the ball within 3 hops is 184–415 games
  and the band shell it would replace is 343–562. Measure the two sets before
  believing a swap like that.

  What works is not traversing at all. `d_from[n] + d(n, A) == d_from[A]` — the
  condition the score counts — is exactly "n reaches A in the shortest-path DAG
  rooted at the start", since every DAG edge steps the depth by one. So every
  candidate's score falls out of one sweep in BFS order, carrying down each node
  the early-layer ancestors that reach it, **capped at two** because that is all
  the score can read. The start half is the mirror image, carrying relative depths
  instead of absolute ones, and it also deleted a BFS that was never needed:
  `bfs_distances(start)[amulet]` is `d_to_amulet[start]` on an undirected graph.
  **29 ms**, a cold boot from 2,188 to 1,301 ms (median of three launches), a warm
  one from 442 to 175, and a memo of four origins instead of 669 — now capped
  besides, by the rule the DAG caches next to it already used. Both sweeps are equivalences argued rather than
  refactors, so `test_run_graph_scoring.gd` checks each against the slow function
  over every reachable game, and the two against each other.

  **The Constellations view was 11px wider than the canvas** — the header's own
  ✕ Close a pixel off the right edge. The first diagnosis blamed the legend, which
  grows with what is on the sky and has two extra chips in the catalog view. The
  legend was made a flow and the page was **still 1291**. Measuring the rows'
  minimum widths named the real one: the **filter bar**, because it carries a
  Region dropdown and an OptionButton is as wide as its widest item — which here
  are the full names of whichever games are hubs of the baked sky. The page's
  width was a fact about the catalog. Both rows are flows now; the legend change
  was right for the wrong reason and stays, as it is the row that grows next.

  **And there is a general fit guard now** (`test_screens_fit.gd`) instead of one
  page-height assertion on the overworld: walk a screen, compare every visible
  Control against the canvas, skip ScrollContainers. It measures against
  `Settings.canvas_width` rather than a literal 1280, because `request_canvas_width`
  exists and a screen that asks for room is fitting rather than overflowing. **It
  found a broken harness before it found a broken screen** — a headless GUT run
  gives the root window 1280x1280, so all fourteen screens reported 560px of
  overflow and the one real finding was buried in it. The file pins the window and
  asserts the pinning took, so that can only happen once.

- **The Collection stopped paying for the whole catalog, and covers stopped
  accumulating forever.**

  A measured pass over the screens rather than the code — the real scenes booted
  headless for script time and under Xvfb for the rest. It found the run screens
  in good shape (`Overworld2` is 154 nodes, `BattlefieldView.refresh()` is 4.5 ms,
  every screen idles at the loop floor with nothing redrawing per frame) and the
  catalog-sized screens paying for all 857 games at once. Three findings, one
  screen, fixed together.

  **A decoded cover was held for the life of the process.** The lazy load that
  made `cover_image` a path until something read it fixed *startup* and moved the
  cost to the first time anyone browses: reading all 857 took **7.35 s and grew
  texture memory from 316 MB to 1304 MB**, and scrolling the Games tab from top to
  bottom did exactly that walk. Nothing ever came back. `GameData` now keeps a
  shared, bounded, least-recently-used set of them. **The budget was measured, not
  guessed** — the star chart never draws more than 19 covers at any zoom, swept
  over the whole range, and the grid keeps a few dozen cells near the viewport —
  so the cap only bites on a walk across the catalog, which is what it is for.
  Evicting drops a *reference*, not a picture: art still mounted in a
  `TextureRect` stays alive until that node is freed, which is what makes it safe
  to evict what is on screen. Same scroll now peaks at 614 MB, exactly the budget.

  **The Games tab built 6,896 nodes** — 857 cells at eight each, **3.29 s to open
  with no rendering in the way**. The cost is *entering the tree*, not the flow
  container sorting: the same 857 cells added to a `Control` outside the tree is
  2.3 ms, to a bare mounted one 1,091 ms, to the real `HFlowContainer` 1,097 ms.
  So "fill it detached and re-attach", the usual trick, buys nothing — A/B'd end
  to end at 1,104 ms vs 1,136 ms. The only fix is not to make them. The flow now
  holds all 857 as **empty panels of exactly the size they will be filled at**,
  and only the ones near the viewport carry their contents; the scrollbar and the
  scroll position are the full catalog's either way. **2,024 nodes, 1,011 ms**,
  and about twenty cells drawn at a time. It costs the tail of the longest titles:
  a cell can only be sized before it is filled if every cell is the same height,
  so the name is clamped to two lines with an ellipsis past it — the median game
  name is 13 characters and fits one line, about one in twenty runs past two — and
  the full name moved to the cell's tooltip. The grid gains even rows in exchange
  for a ragged flow that never lined up.

  **And every keystroke rebuilt the tab.** `text_changed` ran `_populate()`
  directly, so typing `bala` cost 688 ms across its four letters and clearing the
  box back to 857 games cost 1,347 ms in `_populate` alone, every rebuild but the
  last thrown away by the next letter. One `Timer` at the single connect site
  covers all eight tabs. The *text* is still stored on the keystroke and only the
  *rebuild* is deferred, so anything reading `_search` in between — a sort button,
  a filter, a test — sees what has actually been typed. 293 ms and 103 ms.

  Three findings from the same pass were left open here and are fixed in the entry
  above. Two things this entry said about them were wrong, and are corrected
  there: the Constellations view is 11px too wide because of its **filter bar**,
  not its legend (the legend was made to wrap first and the page did not move);
  and `pick_amulet_and_starts` does not have "one call site omitting a cache
  argument" — passing that cache would not have helped, because the loop needs
  distances from each candidate in turn. Both were diagnoses made from reading,
  and both fell over on the first measurement.

- **Seventeen dead pointers in the live docs, and a check so they stay dead-free.**

  Found by sweeping the actual game code for silent-failure classes and coming up
  empty: the dead-code scan, the lambda capture-by-value trap, unguarded signal
  connects, `capture_view_state`/`restore_view_state` symmetry (13 keys written,
  13 read, no gaps either way) and unguarded `[0]` reads all came back clean, as
  did `TODO`/`FIXME` (zero in 64k lines) and every integer division. **The rot was
  in the prose**, which is the layer this project actually navigates by.

  All seventeen traced to the same two renames the project has already done — the
  `2.0` content migration and the combat → games-first cut — with the docs left
  behind. `tools/generate_card_tres.py` is `generate_card2_tres.py`,
  `generate_event_tres.py` is `generate_event2_tres.py`,
  `images/scrolls/Unidentified.png` moved to `images2.0/`, `LootInfoCard.gd` was
  deleted outright (a click used to open a reading card that said the same things
  as the Use screen). Twelve fixed.

  **Two whole documents were describing systems that no longer exist while sitting
  in the live `docs/` folder.** `addon-sheet-authoring-handoff.md` and
  `addon-translation-dsl.md` name `scripts/action/ActionCombat.gd`,
  `scripts/deckbuilder/DeckbuilderCombat.gd`, `scripts/strategy/combat/BattleView.gd`
  and `scripts/runtime/AddonSystem.gd` — four paths long gone — and nothing live
  linked to either, so nothing ever contradicted them. `CLAUDE.md` warns that
  `docs/archive/` is historical; these were outside it, so the warning did not
  cover them. Both are in `docs/archive/` now with the archive README saying what
  they were and why they moved. `sheet-authoring-handoff.md` stays where it is and
  gains a status banner: the items and events halves of the migration it plans
  shipped, the addons half never did.

  **Five paths are missing on purpose and stay that way** — a deleted item that
  `cards-design.md` records as deleted, a mention explicitly labelled "combat-era",
  a temp file whose doc describes creating and deleting it, and two "not built
  yet" forward references. `tools/check_doc_paths.py` knows all five by name and
  the reason for each, and fails on any sixth. It is the same lesson as the
  performance backlog's stale seam table and the OBS overlay's untested page: the
  documentation was accurate when written and nothing re-read it.

- **The drop queue moves out of `Overworld2.gd`, and the seam table that said it
  was a 230-line job gets re-measured.**

  `docs/performance-backlog.md` §1 has said "`Overworld2.gd` is 4260 lines" for
  months. The file was 5623 when that was last close to true and **6114** by the
  time anyone checked — so the three splits it records did their 24% and then
  accretion put all of it back and more. That is the finding, not the line count:
  a seam table goes stale the moment it stops being re-run, and this one was being
  quoted as current while the file grew past its own pre-split size.

  **Where the growth went**, measured rather than guessed: +405 lines of a region
  that did not exist at the last reading (*arriving somewhere you did not choose* —
  card teleports, detours, the stay-or-return question, item aiming) and +138 of
  card/item actions, against a diffuse +30 spread over everything else. A new
  mechanic landed **in** the page rather than beside it. This file does not creep,
  it absorbs.

  **`DropQueue.gd`** takes the §8/§8.2 seam the doc named — everything the run pays
  out and the order it is asked about: the queue, the modal in front of it, the two
  gestures that get a piece off the floor, and the pack that appears for the length
  of a drag. 6114 → 5826. The page keeps `_drop_queue`, `_drop_modal` and
  `_drag_pack` as published views onto the class, because `test_overworld2.gd`
  reads all three off the instance; `_drop_modal` needed a **setter** as well,
  because the tests stand a modal up by hand where they only ever *mutate* the
  queue array. `_notification` stays on the page — a Godot virtual cannot move off
  the Node — and hands both ends of the drag over. The class asks the page four
  small questions (`drops_are_done`, `drops_are_held`, `offer_loot_to_open_screen`,
  `drag_pack_anchor`) rather than reading `Phase` or `_resolving`, which is the
  same "pass phase in, don't read it out" rule the earlier three splits set.

  **The doc now says which seams NOT to cut, and why**, because two of the
  remaining big ones are traps. *Routing* looks like a 606-line region and is
  actually the run loop with a banner on top — `report()` alone is 284 lines of it,
  and splitting on a banner rather than on a mechanic is how you get a class called
  `Routing` that owns `report()`. *The header* is three unrelated things under one
  banner plus four page-wide helpers that merely sit at the bottom of the file.

- **The test suite stops skipping in silence.**

  ~250 tests guard themselves against a run that did not reach their case —
  `if pin == &"": return`, `if _ui._fulfil_checks.is_empty(): return`. GUT only
  reports **Risky** when a test asserts *nothing at all*, so a test that asserted
  once and then bailed reported green: there was no way to tell "2092 passing" from
  "1997 passing and 95 shrugging", and `CLAUDE.md` claimed the Risky problem was
  solved while the pattern that produces it was alive in twelve files.

  Every one of those guards now calls `pending("why")` before returning. GUT counts
  pending separately, excludes it from Passing, and prints it in the totals — so
  the skips are a number you can watch and treat as a budget. On the run that
  landed this, **none of them fired**, which is the answer that was worth having
  either way: the cases are currently covered, and the day one stops being reached
  the totals will say so instead of staying quietly green.

- **Two Ranwid tests that were only usually right.**

  Found by the above, and both the same root cause: the relic the event pays back
  with can carry gold or loot of its own.
  `test_he_asks_for_two_gold_and_charges_two` asserted `gold <= 7` after the press
  — under a comment that already admitted the relic "may carry gold of its own" —
  so a run that rolled a relic paying 6 left 13 and the test failed on those runs
  only. It watches the purse **through** the resolve now and asserts the low-water
  mark, since the certain costs are charged before anything is granted.
  `test_the_potion_price_takes_the_bottle_he_named` asserted a bottle COUNT of
  `bottles - 1`; a relic that pays loot left six where it wanted one. It asserts
  that **the bottle he named** is gone, which is the claim the test's own name
  makes and is true whatever else arrives.

  A third bug fell out of writing the first fix, and it is worth knowing about:
  **a GDScript lambda captures a local by value.** `var low := 9` and a
  `func(g): low = mini(low, g)` closure updates its own copy, and the test reads
  back the number it started with. Use a reference type — the fix accumulates into
  an Array.

- **The OBS overlay is now RENDERED in a test, and it turned out to be lying.**

  `test_obs_companion.gd` is 600 careful lines about the payload — its shape, that
  no `Resource` escapes into it, that the swing forecast matches the turn the
  board really takes. Its own header says why that matters: nothing in
  `overlay.js` fails to compile when a key is renamed out from under it. That is
  right, and the conclusion drawn from it was to test the *producer* harder. The
  consumer is a browser page and it was tested nowhere, so five things shipped
  broken, none of them visible to GUT and none of them the kind of thing you
  notice glancing at your own stream.

  **`hidden` did not hide.** `.cost` and `.hero-row` carry an author
  `display: flex`, which outranks the UA stylesheet's `[hidden] { display: none }`
  — so `drawCost` set the attribute, returned early, and left the PREVIOUS
  forecast on screen. With nothing on the board able to reach you, the overlay sat
  there pulsing **THIS KILLS YOU** at a player in no danger at all: the exact
  failure `_threat()`'s long comment and four tests exist to prevent, arriving
  through CSS instead of arithmetic. The two section labels did the same quieter
  thing, standing over empty rows. `[hidden] { display: none !important }` now,
  globally, because the next element given a `display` would have reintroduced it.

  **The road never walked.** `drawRoad` restarted the auto-scroll on every
  payload, and the game writes up to four times a second while a run moves and at
  least every five seconds when it does not — against a 2500ms opening pause, so
  the strip was reset before it could ever start. Measured at one payload every
  two seconds it sat at `scrollLeft` 0 indefinitely; with 610px of road it needed
  three quarters of a minute of total silence to reach the end. Every stop past
  the sixth was exactly as invisible as the `+7` this scroller was built to
  replace, and less honest, because nothing said they were there. It has a
  signature now, like the checklist.

  **The clocks were frozen.** The checklist's rebuild signature was
  `kind|text|done`, which left `games` out — so an event's or a curse's countdown
  ticked down in the payload and never redrew. A curse sat on "3 games left" until
  some unrelated row changed, then jumped.

  **A beaten Amulet was drawn as one the run never reached.** `.stop.beaten`,
  `.stop.current` and `.stop.amulet` all have specificity (0,2,1), so the cascade
  fell to source order and `.stop.amulet`, last, painted over both — accent
  orange, a hair off `--unbeaten` at a 1px border. The one moment the whole strip
  is built to show was the one moment it could not report. The two channels are
  split now: the **border** says how the stop went, an **outline** says which stop
  is the destination, and the border is 2px, because the outcome was the weakest
  encoding on a page read across a room through a lossy encode.

  **A burst of toasts fell off the bottom.** `player_hit` is emitted per swing, so
  one lost run against five bodies fired six toasts; the ticker was the last item
  in a content-height column inside a fixed-height browser source, and
  `overflow: hidden` threw the newest lines away without a mark — measured, 900px
  of page in the recommended 828px source. The turn's swings are added up and
  spoken once now ("Took 7 damage — 1 shield broke"), the stack is capped at
  three, and the ticker is pinned to the foot of the source and grows upward. That
  last part is what makes the rest of the page a shape anyone can write down: the
  README's layout tables were samples from a median run presented as fixed, and
  they are now a measured range with a real ceiling.

  **And one bug that only existed in an exported build.** `_extract` lifted packed
  art into `user://obs/covers/` keyed on the BASE NAME, and `images/` and
  `images2.0/` hold thirty-three duplicate base names between them (`Clover.png`,
  `Crown.png`, `Isaac.png`, …) — so the first of a pair to be asked for took the
  filename and every later request for the other was answered with the wrong
  picture, permanently. Invisible from source, where `_path_url` finds the file
  where it lies and never comes here at all; invisible in the tests for the same
  reason. The extracted name carries the whole path's hash now.

  **`tools/check_overlay.js`** is the half that was missing: it renders the real
  page in headless Chromium against a heavy synthetic run and asserts every one of
  the above. `npm install playwright-core && node tools/check_overlay.js`. It is
  deliberately not wired into GUT — different runtime, different dependency — so
  it is run by hand when anything under `obs/` changes.

- **Every road says how each stop went, and it is a PER-VISIT fact.**

  A stop is green if that visit beat the game and **orange** if the run walked
  away from it — a missed goal, an escape (§3.2), or a teleport that passed
  straight through without playing at all. One colour for all three because to
  the road they are one fact: you were there and the game is still standing. It
  lands on all three surfaces that draw this road — the overworld's header strip,
  `RunOverScreen`, and the OBS overlay — reading one new accessor so they cannot
  disagree.

  **`beaten_games` could not have answered this**, which is why the run gains
  state rather than the screens gaining a lookup. It is a SET of ids, so a game
  the run escaped and later came back and cleared would light up green on BOTH
  stops the moment it was beaten at either — and the road draws a stop per visit
  precisely so those two trips can differ. `GameState.path_beaten` is a parallel
  array to `path_taken`: false on arrival, true when *that* visit's game is
  beaten. `walked_outcomes()` serves it beside `walked_path()`, and falls back to
  the id set for a save written before it existed — the weaker answer rather than
  no answer, wrong in exactly one case on old saves only.

  `UITheme.UNBEATEN` (#d97821) is its own colour rather than ACCENT, which the
  strips already spend on "you are here": at a 1px border the two would be saying
  different things in nearly the same orange.

- **The road's replay badge goes; two visits were always two stops.**

  A game the run stands on twice has always been drawn twice — `_road` emits one
  stop per entry in `path_taken` and never a merged one — so the "2" on the
  second cover was labelling something the strip had already said by drawing it
  again, and read as though the two visits had been collapsed into one. It is
  gone. `visit` stays in the payload for anyone restyling the page; nothing draws
  it. Now that the strip scrolls rather than trimming, there is room to simply
  show the stops.

  Its test changes with it — from asserting the numbering to asserting the thing
  that actually matters, which is that the road is a SEQUENCE and not a set: two
  visits, two covers, and a strip never shorter than the route.

- **The overlay page can render half of itself.**

  A scene usually wants the camera partway DOWN the overlay column rather than
  under all of it, and OBS cannot interleave scene items with the inside of a
  browser source. So `overlay.html#top` draws the hero card and the game in play,
  `overlay.html#bottom` draws the checklist, the road and the ticker, and no
  fragment still draws everything. Point two browser sources at the same file and
  put whatever you like between them; they read the same `state.js`, so they stay
  in step for free.

  Measured, the halves are 325 and 426 of the page's 735 — so a 248px camera
  between them totals 999 of a 1080 canvas and fits with room to spare, while the
  game keeps 77% of the width. **Chat does not fit there too**: 81px is left, and
  81px of chat is not chat. The README says so rather than leaving it to be
  discovered, and keeps the two-sidebar layout for when chat has to sit directly
  under the camera.

- **The road scrolls itself instead of turning stops into a number.**

  It was capped at twelve covers with a "+7" where the rest had been. That is the
  wrong trade for this strip in particular: the road is the one part of the page
  that is about *where the run has actually been*, and a stop rendered as a digit
  is a stop nobody can see. It walks sideways now when the run outgrows it —
  pause, creep, pause, snap back — exactly as the checklist walks down.

  **One walker, both axes.** The checklist's scroller is now a small state
  machine keyed by element id with an axis on it, so the road reuses it rather
  than growing a second copy; the edge fades that appear only where content is
  really hidden come along for free. `MAX_ROAD` survives at 40 purely as a safety
  valve against a pathological run putting hundreds of covers into a file written
  four times a second, and `dropped` still rides the first stop for the day it
  bites.

  Also documents a scene layout in the README — game, overlay, camera and chat on
  a 1920x1080 canvas with no overlaps and nothing scaled — plus the measured
  height the Browser Source actually needs (828, for ~735px of content and ~815
  with the ticker full) and the `zoom` escape hatch for making the page bigger
  without resampling it.

- **The overlay is legible from the side of a stream.**

  Three passes over the same problem: this page is read at a glance, at a
  distance, over moving video, through a lossy encode.

  **The palette was measured rather than eyeballed.** The card composites over
  the capture, so a bright game eats into every contrast ratio on the page.
  Against the card over a dark, a mid and a bright ground, UITheme's `TEXT_FAINT`
  scored **2.33–3.31** and `TEXT_DIM` **4.36–6.19** — both under AA at the sizes
  they are used, which is exactly why the section labels and the goal subtitles
  washed out. The overlay now runs its own lighter pair (`#9a9183` / `#c4b8a2`,
  worst-case 4.6 and 7.3) rather than quoting the game's, because the game's are
  read on an opaque page at desk distance and these are not.

  **The card went from 0.88 to 0.95 opaque**, which is the single biggest lever
  there is and costs nothing — the card was never meant to show the game through
  it. **Every piece of text carries a dark halo** now, inherited from `#overlay`,
  which is what holds thin light-on-dark strokes together through an encode; the
  two dark-on-light badges opt out, since a dark halo smears those rather than
  protecting them. The smallest labels went up a point, and completed goal rows
  went from 0.45 to 0.62 opacity — the strike-through already says "done", so the
  fade only has to rank them, and at 0.45 they had stopped being readable at all.

  **The attempt count moved to the cost line** — "Attempt 4" under *Lose a run* —
  from a chip in the Now Playing card, a long way from the consequence it belongs
  to. It reads as the attempt the forecast is FOR, which is the next one up.

  And the timed-badge clock went to 11px. It had been set to 9 in the commit that
  fixed it having no size at all, which was a fair correction to a badge covering
  the whole sprite and a size too far the other way once it applied.

- **A swing on the overlay is the body throwing it.**

  The cost line was a row of bare numbers, which said how much and never *who* —
  and who is half of what the player is deciding about, because the boss's swing
  and the fly's are not the same problem. Each mark is that body's own art now,
  at 28px, with the corner badge carrying the binary: a **shield** means the
  swing is eaten whole (and the face behind it desaturates), a **number** means
  that much Health.

  **Whether the art survives being drawn that small was measured, not guessed.**
  The roster is wildly heterogeneous — `images2.0/enemies/` runs from a 19×10
  sprite to a 734×841 painting — so the widest range in it was rendered at 22 /
  28 / 34 / 40 and looked at. It reads fine even at 22: the art is bold and
  silhouette-driven, which is exactly the property that survives downscaling. 28
  is the pick, legible with room for eight or nine swings across a 440px overlay,
  which is more than a board ever puts in reach.

  The blocked faces are deliberately **not** drained all the way. At full
  grayscale and 0.7 brightness the darker bodies went unreadable, which throws
  away the reason for using faces: the player needs to see which body the shield
  is being spent on, not merely that one is.

  A body with no art still falls back to the bare number the row used to be made
  of, and a test asserts that every goal-enemy and every boss has art so the
  fallback stays theoretical. "On you" is now "Statuses".

- **The overlay says what a lost run will cost, swing by swing.**

  A lost run is the decision the honour system is actually made of, and the
  overlay was describing it with a summed "13 incoming" sitting next to a row of
  shield sprites — two true numbers that between them said nothing about the rule
  that decides it. **One shield stops one HIT outright, whatever that hit was
  for** (`_take_hit`), so two shields against three small swings is a completely
  different position from two shields against one enormous one, and the sum hides
  exactly that.

  So the cost is drawn as **one mark per swing**, in the order the resolver takes
  them: the blocked ones as the shield that breaks on them, struck through; the
  rest as the damage they land; and the sentence after it — `= 2 shields, 6
  damage`. Left to right the row IS the mechanic, countable rather than inferred.
  The same forecast is hatched onto the health bar over the HP that would go, so
  it is legible as a quantity as well as a number, and a forecast that would end
  the run says THIS KILLS YOU rather than leaving it to be worked out.

  **`_threat()` mirrors `_take_hit` step for step instead of re-deriving it**,
  because a forecast that is merely plausible is worse than none: the player's
  damage-taken mods land first (Marked doubles what arrives), a swing modded to
  nothing spends no shield, Pierce takes both pools past, and the timed pool
  blocks first (§4.3). Nothing in it mutates — a test asserts the live shield
  pools survive being forecast at, and another takes the prediction and then makes
  the board resolve a real `attempt_turn()` to check the Health that actually
  went.

  **Two accuracy bugs came out of writing it down.** `incoming` was summing every
  body `in_front`, which (a) counted the staggered and the stunned, who do not
  swing at all, and (b) missed every Ranged body, which strikes from further back
  than the front column — `can_strike` is the resolver's own test and is what it
  uses now. It also read `enemy.damage` off the resource instead of
  `enemy_damage(entry)`, so every point of Strength on a body was missing from the
  threat.

  The shields and statuses are **two labelled rows** now rather than one strip.
  They were adjacent sprites of the same size and the shields read as two more
  statuses, when they are the player's own and are precisely what the line above
  them spends. And the "incoming" chip is gone: it carried the raw pre-shield
  total, sat two lines above "6 damage", and contradicted it at a glance.

  Also caught a `:has()` selector on the way in — Chrome 105, the same trap as
  the `color-mix()` removed in the entry below, and on a page rendered by whatever
  CEF the streamer's OBS was built against. The class is set from JS instead.

- **The overlay draws statuses and shields instead of naming them.**

  They went out as text chips — "Strength 3", "Burn (2g)", "2 shields" — which is
  a word with no picture behind it on the one surface in this project that is
  read at a glance from across a room. They are **sprites now, under the
  portrait**, which is both where the board puts them and what they look like
  there: `StatusData.image` and `UITheme.SHIELD_ART` at 22px with
  `UITheme.TIMER_ART` in the corner of anything borrowed, quoted from those
  constants rather than by path so the board and the stream cannot end up drawing
  different armour.

  **The tint is the board's rule, which was not the one the chips used.**
  `BattlefieldView._status_pip` colours on what the SIDE DOES — a `bonus` or a
  `goal` is an opportunity and reads gold, anything else taxes you and reads red
  — where the chips coloured on Buff/Debuff, so a buff that taxes came out the
  wrong colour. All 7 statuses in the catalogue have art, and a test says so, so
  the letter fallback under a missing picture stays a safety net rather than the
  usual case.

  Two things fell out of doing it. The **shields were being under-reported**:
  `_vitals` sent `GameState.shields` alone, which is only the pool that expires
  at the report, so a run holding permanent `bonus_shields` on top of it read as
  having fewer than it had. Both pools go out now, apart and totalled, drawn in
  the board's order — the pool that stays nearest the portrait and bare, the
  timed ones after it under the clock, position and badge saying the same thing
  twice. And the pips were briefly put *inside* the 56px portrait column, which
  is the obvious reading of "under the character icon" and completely wrong in
  practice: a pip is about 40px wide, so seven statuses stacked one per row and
  made the hero card 283px tall. Full width and wrapping, the same card is 126.

  Also drops `color-mix()`, which had expressed the pip's tint in one line the
  way `UITheme.flat` does. It needs Chrome 111 and OBS ships whatever CEF its
  build was cut against; an unsupported colour function is not an error anybody
  sees, the declaration is simply dropped, and the pips would have lost their
  tint on the streamer's machine while looking correct everywhere else. Written
  out as plain rgba, along with an `inset: 0` beside it.

- **The OBS companion overlay is built** (§9), and it is not a Godot window.

  §9 has been the deferred slot since the redesign opened: a "slim companion
  window" for the audience, architecture "revisit once the mechanics are locked".
  The mechanics are locked. The two options it named — a Godot `Window`, an
  always-on-top scene — both answer the problem by adding a second thing for OBS
  to *capture*, which means fussy transparency and no way to restyle anything
  without a rebuild. So the game does not render the HUD at all: `ObsCompanion`
  writes the run to `user://obs/` and **OBS renders the page** as a Browser
  Source.

  **The transport is a `<script>`, and that is the load-bearing decision.** OBS
  renders a local page from a `file://` URL, and Chromium refuses every
  `fetch()`/XHR such a page makes at a sibling file — no origin to grant, so it
  is an unfixable CORS failure short of asking a streamer to launch OBS with
  `--allow-file-access-from-files`. A `<script src>` has no such restriction. So
  the state is written *as* an assignment — `window.OBS_STATE = {…}` in
  `state.js` — and `overlay.js` re-loads it four times a second with a
  cache-buster. Covers ride the same way, as `<img src="file://…">`. No server,
  no port, nothing to configure but a path.

  **Writes are debounced and deduped, over a heartbeat.** `loop_changed` fires on
  every frame of a board animation and almost none of those frames move a number
  the overlay draws, so a change only marks the payload dirty and it is written
  at most 4/sec, and not at all when the content came out identical. Underneath
  that is a 5-second heartbeat, which is what lets the page tell **"the run has
  not moved" from "the game is not running"** — the same thing on disk, very
  different things on a stream. The streamer who alt-tabs into Hollow Knight for
  ninety minutes changes nothing, and an overlay that greyed itself out for that
  would be useless exactly when it is the only thing on screen. So the page dims
  only when the beat stops.

  **What it shows is §9's list grown into the current build**, and the biggest
  addition is the one §9 only half had: **the checklist, live**. A viewer
  watching someone play Hollow Knight has no idea they are doing it to "defeat 3
  bosses without healing" — that sentence is the whole honour-system premise and
  it was nowhere on the stream. Every row the report panel would draw is on the
  overlay now (body goals, bonuses, `instead` rows, status objectives, event
  goals, curses), each with its tick, scrolling itself when there is more of it
  than there is room, flashing green at the moment a row is crossed off. Beside
  it: health as a bar that pulses under 30%, shields, **what the front line
  swings for if the next turn resolves as the board stands**, the attempts
  already spent, the statuses riding the run, and a ticker of what just happened.

  **The road is `RunOverScreen`'s route strip drawn live** — every stop walked,
  replays numbered the way that screen numbers them, **ending on the Amulet
  whether or not the run got there**, dashed until it does. Without that terminus
  the strip is a list; with it, it is progress.

  **There is no headline goal line on it, and there must not be one.** A game has
  no goal of its own (§7.2): the goals are the *bodies'* goals — every body
  following the run, not only the one that arrived with the game in play, which is
  an ordinary follower from the moment it lands — plus what a status, an event or
  a curse is asking of the player. So the checklist is the whole of it, every row
  owned by the body or the clause it came from and saying so. `_goals` walks
  `GameLoop2.stack` and never `arrival()` for exactly that reason, and a test
  counts the rows against the board so a "this game's goal" row could not creep
  back in unnoticed.

  Two more rules the code keeps and a change here must keep. Goal text is always
  `GameLoop2.goal_text_for`, never `enemy.goal` — the resource's stem says
  nothing about the clauses a status has bolted onto it since (§13), which is the
  exact mistake §13's own comments call out. And the rows are read from
  `GameLoop2`/`GameState` **directly, never from `ReportChecklist`**: that is a
  Control tree which only exists while the overworld is on screen, and being
  right when the game window is behind a stream is the entire job.

  The page ships in `obs/` and is **reinstalled over `user://obs/` at every
  boot** — a stale copy there reads exactly like a broken overlay.
  `user://obs/custom.css` is the other way round: created empty once, never
  written again, and loaded last so anything in it wins. Settings grows a
  *Stream overlay* section with the toggle and the absolute path to paste into
  OBS, because `user://` is somewhere different on every platform and a streamer
  who cannot read it off that screen cannot set this up at all.

- **Loot an event pays lands on the event.**

  Buying three potions from the Woman in Blue used to hand you a second window
  on top of the shop you were standing in: `gain_potion 3` fires
  `GameState.offer_loot`, and the page answered that with its own drop modal. The
  bottles belong where the decision was made. `Overworld2._on_loot_offered` now
  gives an open event first refusal — the same courtesy the post-combat screen
  already had — and `EventModal2.add_loot` puts the pieces on the event's own
  table: the embedded drop screen the Potion Lab opens with, with the offer, the
  live 3x3, the drag between them and the bin.

  So an event's table has two ways of arriving and one appearance: `Opens With`
  puts it there before anything is pressed, a payout puts it there when a choice
  pays. Both now carry a **take-all** button, which the post-combat screen's copy
  deliberately does without — an event's pieces are usually an order the player
  just placed, and collecting a purchase should not cost three drags. The drag is
  still there for putting a piece in a chosen slot, and the bin is still "leave
  it" said with the hands.

  **The event's way out is the table's way out, so it counts what is on it**:
  press Onward with two bottles still on the counter and they are left there, and
  the button reads "Onward   (leaving 2 behind)" while they are — live, off the
  table's own `changed`, so it is never warning about a bottle already in the
  pack. The same sentence `PostCombatScreen.exit_text` has said all along. A
  closing choice that pays loot no longer skips its epilogue either, since the
  table standing on it is the thing still being answered.

  A HIDDEN event refuses a payout and the page falls back to its own drop screen:
  a table nobody can see is worse than a window.

  **The table gives way before the buttons do.** A drop table asks for enough
  room to stand the 3x3 up in one piece, and on an event carrying prose, an
  outcome line AND a table that is more than a 720p window has — which put
  "Onward   (leaving 3 behind)" below the fold of the scrolling column, so the
  way out was something you had to go looking for. `EventModal2._fit` now hands
  the overflow back to the table (`LootDropModal.shrink_body`, floored at the
  ordinary embedded height), because a table that scrolls is a great deal better
  than a way out that is off the bottom of the screen.

  Two more only-usually-true assertions came out with it, both in tests written
  in this session's earlier commits: the two events that charge Gold for a
  RANDOM relic asserted the purse to the coin afterwards, and Old Coin pays 6
  Gold the moment it is picked up. They assert the price off the cell and charge
  it on its own now, and only that the relic arrived.

  A second latent flake turned up on the way and is fixed rather than reseeded:
  `test_bombing_the_escort_clears_the_handle_it_was_held_by` asserted a board
  exactly one body deep after the bomb. The escort is a RANDOM body off the
  roster, and some of them leave something behind when they are destroyed — bomb
  a Slime and you get two smaller Slimes, which is the body doing its job. It
  failed on about one run in twenty, on nothing but which escort was rolled, and
  now asserts what it is named for: the handle cleared, the bombed body gone, and
  the game's own enemy still standing.

- **The Woman in Blue, and Ranwid's gold ask settles at two.**

  Slay the Spire's pale woman: a shop with one thing on the shelf and no
  interest in your browsing. Buy one, two or three potions at a Gold each, or
  leave and be shown out by her fist. **It needed nothing from the format** —
  three prices for the same thing and a way out, authored entirely out of tokens
  the sheet already had, which is the first event since Whispering Hollow that
  can be said of.

  `gain_potion N` OFFERS rather than grants, so the bottles arrive on the
  ordinary drop screen: the same three-offers-and-your-3x3 the Potion Lab embeds
  and every kill drop opens. Buying two potions ends with the same drag into the
  same nine slots as finding two, and the nine-piece cap gets its say. Her fist
  is prose — `Leave` is `nothing`, and the WHAM is the Result cell. Slay the
  Spire charges Health for walking out; an event that opens on a three-Gold
  Requirement and then bills you for declining is a mugging rather than a shop.

  **We Meet Again's gold price is a flat 2**, where it was authored as a rolled
  2-6 on the original's "varying amount". This economy is priced in single
  digits, where 2 to 6 is the difference between a small ask and most of what you
  have — a price that swings that far is one nobody can plan around. The
  `lose_gold <lo>-<hi>` form and the `<gold>` hole went with it: a DSL token with
  no author is a token nobody maintains, and the button says the number outright
  now.

- **We Meet Again!, and the man you have now met twice.**

  Slay the Spire's Ranwid, which makes Ranwid the Elder (Slay the Spire 2) the
  second meeting with the same disheveled fellow who is certain you know him.
  Both are in the bag on purpose, and what tells them apart is what he asks for:
  the older event wants a **card** out of your pack where the newer one wants a
  relic.

  Give a potion, give a varying amount of gold, or give a card — each pays one
  random relic — and **[Attack]**, which costs nothing, pays nothing and is the
  joke. The asymmetry the original runs on is the whole texture, so it is kept:
  the three prices are picked out and SHOWN to you before you choose, while the
  relic is "look what I've got for you today" and is not named until it is in
  your hand.

  Two new tokens for it:

  * **`lose_card [uncommon+]`** — the third thing a pack carries, rolled and
    named on the button like the potion and the relic before it. `uncommon+` is
    Ranwid's own standard (he wants something worth studying, and a Common is
    not it), authored as a modifier so an event that wants any card at all does
    not have to say so.
  * **`lose_gold <lo>-<hi>`** — a price the RUN settles rather than the sheet.
    Rolled when the event opens, clamped to what the purse actually holds (he
    cannot ask for more than you have, as in the original), quoted on the button
    through the new `<gold>` hole, and charged at exactly the number quoted — a
    fresh roll at the press would take an amount the player never agreed to. A
    literal `lose_gold 3` is still a fixed price; Gold only, because a Health
    cost you cannot read before pressing is a death trap.

  The gold is scaled rather than copied: Slay the Spire asks 50–150 of a purse
  that runs to hundreds, so this asks 2–6 — the floor is the two Gold this
  economy is priced in, and the ceiling keeps the original's 1:3 spread.

  He turns up for `gold>=2` and nothing else, where Ranwid the Elder gates on all
  three of his prices. [Attack] is why: the event is never a dead end even on an
  empty pack, and the potion and card buttons hide themselves when there is
  nothing behind them.

  One latent flake fell out of the new roll and is fixed rather than reseeded:
  `test_the_board_gives_up_height_while_it_is_sharing_its_column` asserted that a
  machine's panel SHRINKS the board's cells, which is only usually true.
  `fitted_cell` takes the smaller of the width and height budgets and clamps to
  CELL_MIN, so from eight columns up the width budget already has the cell at the
  floor and the height it gives up changes nothing — correct behaviour reading
  exactly like a board that refused to share, on whichever runs rolled a wide
  enough board. It now asserts the budget moving, the cell never growing, and the
  real shrink on a board where height is what binds.

- **Two from Tiny Rogues: the Potion Lab and the Golden Monkey.**

  Both wordless, the way the Arcade Room is, and between them they are the same
  authoring lesson from opposite ends — one needed a new column and no new
  tokens, the other a new token and no new column.

  **The Potion Lab is an event that is a table rather than a question.** Three
  potions on the bench when it opens and one button, `Leave`. There is no
  *Take*: a button in front of a table you can already see is a click that
  answers a question nobody asked. What draws the bench is the REAL drop screen
  — `LootDropModal.embed`, the section the post-combat screen already carries —
  mounted between the event's machines and its buttons, so the bottles, the
  player's own 3×3, the drag between them, the bin and "use it where you stand"
  behave exactly as they do everywhere else. Nothing about a potion had to be
  re-taught to the event modal.

  It arrives on a new event-level column, **`Opens With`**: what the event is
  already doing before anything is pressed, as `offer_loot <kind> <n>`. A
  sibling of `Prompt` rather than an `Effect` cell, because an `Effect` fires
  when a choice is pressed and this fires when the event opens — and
  deliberately not the whole DSL, since a cell that could write `lose_hp 3` here
  would be an event that hurts you for reading it. It is an OFFER and not a
  payout, which is the whole difference from `gain_potion 3`: that token hands
  the same three pieces over, this one puts them on a table and lets you take
  what you want. Anything still on the bench when you leave is left there, the
  way the arcade's cabinets are. Rolled once, when the event opens, so a repaint
  cannot deal a different three.

  **The Golden Monkey is a point of Luck against a curse you don't get to
  pick** — `gain_stat luck 1; add_curse random`. The roll happens when the
  button is pressed, so the line under it says "+1 random Curse" and names
  nothing; naming one there would be the button lying about which. **A random
  curse is never a permanent one**, and that is the rule rather than the
  monkey's exception: a permanent curse is a price something specific charges —
  Curse of the Bell is what the Calling Bell hangs on you — and a random draw
  that could land one turns an idle button into a coin flip on the rest of the
  run. A curse authored with `Timer: 0` opts itself out of every random draw by
  saying so.

  Ranwid the Elder's credit line is filled in in the same pass: Slay the Spire 2
  — and one bug the new tests caught with him: he could hand back the relic he
  had just eaten. The moment a relic leaves the pack it is a relic you do not
  own, so `gain_random_item`'s "prefer what you don't have" preferred it. What
  a choice takes is now written into the effect context (`given_item`) and the
  payout in the same breath excludes it.

  Both events ship with **placeholder art** at `images2.0/events/PotionLab.png`
  and `GoldenMonkey.png` — a flat panel with the name on it, so the catalogue's
  "every event has art" test has something true to check. Drop the real PNGs at
  the same paths and nothing else has to change.

- **Ranwid the Elder, and prices paid in things rather than in numbers.**

  A new event (`docs/event-sheet-authoring.md` §14): the oldest person you have
  ever seen, who greets you like an old friend you have never met and eats
  whatever you hand him. Three prices — two Gold, one of your potions, one of
  your relics — and what it costs you to give is what he pays for: Gold and a
  potion each buy a random relic, and a relic buys two.

  He needed four small things, and each of them is now the sheet's rather than
  his:

  * **`Requirement` takes `and`.** Every one of his buttons spends a different
    kind of thing, so `gold>=2 and potions>=1 and relics>=1` is the gate — a run
    short of any one of the three would open him on a shelf he cannot fill,
    which is the failure the Relic Trader's `relics >= 5` prevents one price at
    a time. Clauses are ANDed only; an `or` gate *is* the half-empty event. A
    single clause keeps the flat shape it always had, so the eleven rows
    authored before this one regenerate byte-identical.
  * **`potions` is a gate stat**, counting bottles in the pack, identified or
    not — an unknown potion is as good a gift as a known one.
  * **`lose_potion` / `lose_relic`** charge one thing rather than a number.
    Which bottle and which relic is rolled when the event opens and held while
    the modal is up — the Relic Trader's contract exactly, for the same reason:
    a button reading "Give Swirly Potion" has to still mean that bottle when it
    is pressed. The relic is drawn from the rollable pool, so a Starter, a Boss
    relic and an Event relic are as safe from an old man's appetite as they are
    from the trader's coat. `<potion>` and `<relic>` are the name holes that let
    the sheet write the sentence without knowing the name — `fill_trade_names`
    became `fill_name_holes` and fills all four.
  * **`gain_random_item N`** hands over N relics off the rollable pool where he
    stands, rather than banking a chest the reward screen opens after the event
    has closed. Prefers what you don't already own, and writes what it rolled
    into `{ITEM}`.

  A price he cannot be paid is not a button: the Requirement keeps him off the
  node, and `choice_available` holds if the pack empties underneath him.

- **The checklist is two sections, and the enemies are one of them.**

  The list already grouped its winning-run rows under a header; everything else ran
  together underneath, so an event goal, a curse and a body on the board were three
  rows of the same weight in the same column. They are not the same kind of thing,
  and the difference is *when they are answered*: a status goal, the level-up, an
  event goal and a curse are all settled when the game is handed in, and an enemy
  row resolves the second you confirm it — the body takes its hit, its loot lands,
  no take-backs.

  So all four kinds of settled-at-the-end row nest under **On a winning run:**, the
  way a bonus nests under the body it hangs off, and the bodies come last under
  **Enemies**. That header is a label on a section rather than a sentence the rows
  finish, so it sits flush and so do they. Both are drawn only when they have
  something under them. Both states of the panel — the standing list while choosing
  and the report step while playing — take the same two sections in the same order.

- **A curse row leads with its own picture.**

  A status row leads with its symbol and the level-up with the character's face; a
  curse — the one purple row on the list — led with nothing, on a list that is
  scanned rather than read. `images2.0/curses/` has had the art all along and
  `CurseData2.file` has had the name; what was missing was anything that loaded it.
  It loads **lazily**, the way `GameData.cover_image` does and deliberately not the
  way `StatusData.image` does: a typed `Texture2D` export resolves eagerly when
  `Data` walks the folder, and three files is not what that rule is protecting
  against — it is there so the fortieth costs nothing either.

- **The event and curse rows arm instead of confirming.**

  Both used to raise "This resolves right now, and it cannot be taken back" and
  lock: an event goal paid out on the spot, halfway through a game you had not
  finished, and a curse row locked a promise whose tick does nothing until the
  report reads it either way. They behave like the status goals now — on and off as
  many times as you like, and the report is what cashes them
  (`resolve_event_goals`, which was already the path for anything left ticked). The
  ledger line for a curse you followed moved to the report with it.

- **Loot's click-to-read card is gone.**

  A piece in the pack answered a click by opening `LootInfoCard`, and its Use button
  opened a second screen that led with the same art, the same kind, the same
  Preference and the same description before asking whether to spend it. Two screens
  for one piece, and the one that could not decide anything was the extra. Reading a
  piece is its hover card now; looking at it properly is the Use screen.

- **An unidentified piece says `???`.**

  Each kind wrote its own paragraph — *"Unidentified — reading it is a gamble. Its
  Preference could be Positive, Negative, or Neutral"*, and a longer one for a wand
  about how many zaps might be in it. All of it was already on the screen around it:
  the Unidentified chip, the Preference chip that is missing, the button that spends
  it. `LootSystem.UNKNOWN_TEXT` is the one blank all five kinds show instead.

- **A use that does nothing teaches you nothing.**

  This reverses "identify first, always" (potions-design §4.5), which paid the
  information out even when the effect landed on nothing. Identification is
  learn-by-**use**, and use means watching the thing work: a wand zapped at an empty
  square, a bottle smashed on empty ground, a Scroll of Identify read with nothing
  unidentified in the pack, a 48 Hour Energy taken with nothing chargeable — none of
  them showed the player anything, so none of them writes the name down. Every
  system's clause helper reports whether it actually landed (`_apply_one` returns a
  bool now, the way `WandSystem`'s and the potion throw's already did) and the
  identify hangs off that.

  The consequence, said out loud: **Wand of Nothing and Potion of Uselessness can
  only be learned from a Scroll of Identify.** That is the right answer rather than a
  gap — from the inside there is nothing to tell them from a stick aimed badly.
  Cards are untouched: there was never anything hidden about a card.

- **The Identify picker is the pack, not a list of names.**

  Choosing which piece to identify was a column of text buttons, and every unknown
  capsule in the game is called "Unidentified Pill" — so the one screen whose whole
  subject is *which of these* could not tell them apart. It draws them as cells now,
  at the pack's own size, with the art the player has been looking at all run.

- **The Wand of Invisibility hides the body it hits.**

  Invisibility is a spawn-time ability and it was implemented at the spawn and
  nowhere else, so a body zapped with the wand carried the ability and went on being
  drawn — nothing spawns twice. The five abilities that are true from the moment
  they are held now live in `GameLoop2._ability_takes_hold`, which the spawn path
  and `grant_ability` both go through.

- **Regenerated from the sheet.** The statuses' On Enemy prose — including Burn's
  "beat *w* run", fixed in the workbook itself (`tools/_statuses_burn_typo_fix.py`)
  rather than in the `.tres`, which the next regeneration would have reverted — and
  **Ultrapool** with its two influence edges (from Super Auto Pets and Balatro).

- **The checklist says which half of a goal a buff put there.**

  A status on a body — or on the *player*, which taxes every body's goal — adds a
  clause: *"and you must get 3 achievements"*. `goal_text_for` joins those onto the
  goal as one run-on sentence, and this list printed that sentence whole, in the
  row's own grey. The one question a player asks of a goal line is which part of it
  a buff put there, and the line answered it only by being read carefully.

  So the enemy row carries the **goal and the name** now, and each add-on hangs
  under it as its own indented row in the colour that says what kind it is: the
  required clauses **red**, the ways out and the bonuses gold. That is the split
  the game-choice modal and the enemy card have drawn with `UITheme.addon_row` for
  as long as it has existed, in this list's own furniture. A clause row has no tick
  box — it is not something you claim, it is part of what has to be true before the
  row above it can be ticked.

  It also **stops the list saying the same thing twice**: `goal_text_for` carries
  the `instead` add-ons too, and `_add_instead_rows` has drawn those separately all
  along, so an enemy with a way out had it in the sentence *and* under it.

  The **record** is unchanged and still takes the full sentence — a line in the
  completed-goals log has no rows beneath it to carry the clauses.

- **A body's buffs ride its checklist portrait.**

  The board draws a body's statuses as pips beneath it; this list drew them
  nowhere. A clause only ever appears for a status whose goal-facing side does
  something, so a Strength on the front-line body said *nothing at all* on the one
  screen the player is looking at while deciding what to do about it.

  The portrait grows a strip of its own, in the same place and order the board puts
  it. Small (14px against the portrait's 26) and flowed to the portrait's own
  width, so a body carrying six of them stacks tight lines under its picture rather
  than shoving the goal text off the right of the column; past six the tail is a
  `+N` chip, because the exact count of a long one is a question for the hover and
  these rows have a 625px page to fit inside.

  **The winning-run review got its pictures too.** The confirm behind "✓ Completed
  Game" is the last screen before the claim is irreversible, and it was the one
  place the leading symbol was dropped — so a status goal leads with its own
  symbol there and the level-up row with the character's icon, exactly as they do
  on the list behind the panel.

- **A wand does not say how many charges it has until you know what it is.**

  This reverses §6.2 of the wands design, which had the count shown either way on
  the argument that how many zaps are left is what you are buying a slot for. It
  is — and that is exactly why knowing it for free was worth too much. The charge
  count is the rarity ladder read a second way: the two Legendaries carry one each
  and the Commons three or four, so a readable count handed the player the rung
  without a zap being spent, and let them decide about the slot on arithmetic
  instead of on the risk. One zap answers both questions at once, which is what a
  zap is for.

  `LootSystem.charges_known` is the single gate the tile plate, the hover subtitle
  and the gamble line all ask; the pack tile keeps its bottom-left plate and wears
  a `?` in it, because a blank corner would say this stick has *no* charges rather
  than that you have not counted them. `LootSystem.charges` stays unconditional —
  what the pack holds does not depend on what the player has worked out — and the
  outcome screen still counts unconditionally, since reaching it means the stick is
  already identified.

- **Two new enemy abilities, and the sheet rows behind them.**

  **Entry Summon (X, Y)** is a summoner that is not a wall: it spends its *first*
  turn laying X escorts and every turn after that walking and swinging like
  anything else. The escorts go on random free squares **adjacent** to it rather
  than in the single cell in front — the square a Nested Spawner uses, and what
  makes a boxed-in one idle — so a full lane slows it rather than stopping it. Each
  square is rolled against the board as it stands, so escort two goes somewhere
  escort one left free and one with nowhere to go is simply not laid.

  **Drain (X, Y)** is the one attack rider that takes something killing the body
  does not give back. A thief holds its haul and drops it when it dies; Degradation
  burns loot the next chest replaces; Drain takes a permanent point off Max Health,
  Luck, Scramble, Bash, Dash or Transmute. Nothing goes below zero, and Max Health
  stops at 1 — a run is lost by Health reaching 0, not by its ceiling doing it.

  The Gatekeeper carries both. The generator learned the `Amount, Stats` variables
  shape for Drain's second argument and **checks it against the six stat names**,
  because a misspelled one is a silent no-op on the board with the enemy's card
  still promising it.

- **The Fire tile stops naming the Landmine, and the Scroll of Fire stops
  narrating an empty room.**

  Every authored interaction becomes a line on that thing's hover card, and a
  burning square has no business teaching the player about a unit they may never
  own. The pairing is unchanged — the Landmine still authors `tile fire` and
  `_settle_cell` unions the two sides — so fire dropped on a mine and a mine
  dropped in fire still annihilate each other. Only the half that *says* it moved.

  The scroll's status clause said "Nothing out there is listening." when it found
  nobody, which read as a fourth thing the scroll did rather than as the absence of
  a third. The log is a list of what landed, and a clause that landed on nothing
  belongs in it exactly as much as one that was never authored.

- **"✓ Completed Game" asks, and what it asks with is the winning-run rows.**

  Every other row on the checklist raises its own "did you really?" the moment it
  is ticked, because that is the moment it resolves. The winning-run rows are the
  opposite: they have been armed and disarmed all game with nothing happening, and
  pressing this button is the one irreversible thing about them. So they get their
  safeguard here, at the moment that is actually final for them — the confirm
  carries each status goal and the level-up with the box exactly as the player
  left it, still changeable, and a **notes field beside each one**.

  The boxes on the panel are **mirrors**, not a second source of truth: each one
  writes straight through to the checklist's own CheckBox, which is what
  `ticked_status_claims` and the report's `leveled` read. So a change made on the
  panel is a change made on the list behind it, and Cancel leaves both exactly as
  they were — only the unsaved note text is dropped, as a No drops the note on any
  other confirm.

  **This is also where the note came back.** It used to ride the level-up row's own
  confirm and went with it when that row started arming; a note field on a box you
  can simply untick is a question with no moment attached to it. Status goals get
  one too, against the (game, status) pair — `GameStats.status_goal_log`, mirroring
  `levelup_log` and paired for the same reason: "beat every boss without getting
  hit" reads completely differently at Hades and at Balatro.

- **Everything a level-up paid shows up on the haul screen.**

  A level-up was the one reward on that screen with nothing to show for itself. A
  chest it granted got a section, and the +1 Dash and the +1 Gold went straight
  onto the header bar and said nothing anywhere — on the one screen that exists to
  answer "what did the evening earn", which is the wrong place to be quiet.

  There is a panel above the chests now: the condition that was met, and every stat
  line the level actually granted. **The chain, not the level** — a Crown doubling
  it paid twice, so `_apply_level_up` collects the applied lines across its whole
  loop and returns them, and the report carries them into `_post_snapshot`.

  And Rodney's `loot` reward goes through `offer_loot` rather than `add_loot`, so
  it lands on the haul screen's own table beside the chest and the game's drop
  instead of appearing silently in the pack — and, when the pack is full, gets
  asked about rather than swallowed. The `scroll` arm moves with it.

- **The winning-run condition is said once, on the header.**

  Every row under it carried the `On a winning run,` prefix for a while, which put
  the phrase three times into five lines of the narrowest column on the page and
  wrapped rows that had fitted. The indent is what ties a row to the header — that
  is what an indent is for. The **ledger** still says it in full on every line
  (`GameLoop2._record_player_objective` and the level-up's line in
  `Overworld2.report`): that record is a flat list of sentences on another screen,
  with no header above them to inherit the condition from.

- **The winning-run section: the player's status goals and the level-up arm rather
  than resolve, and say what they actually need.**

  Both ask about something the hour at the game does not settle. "Beat every boss
  without getting hit" and a character's level-up condition are claims about a
  RUN — and, since the `statuses` sheet was reworded, about a run **taken to a
  win**. Every other row on the checklist is about the game in front of you and
  resolves the second it is confirmed; these two were doing the same thing, which
  meant paying out for something that had not happened yet.

  They behave like an **enemy's bonus row** now (see the entry below it, which is
  the same argument pointed at a different row): the box goes on and off as many
  times as the player likes, there is **no confirm** because there is nothing yet
  to take back, and the **report** is what cashes it — `_resolve_status_claims`
  for the status rows, the `leveled` branch of `Overworld2.report` for the
  level-up. **An escape cashes them too**, because an escape is a report. The tick
  lives in `GameLoop2.armed_rows`, so a repaint and a reload both keep it, and it
  goes with the game like every other per-game record.

  They also **read** as what they are. Every player-side row is prefixed
  `On a winning run,` and the level-up says
  `On a winning run, leveled up — <condition>`; both nest, indented, under one
  `On a winning run:` header, on the standing list and on the report step alike.
  The row text is built from the Effect DSL rather than from the sheet's prose
  column, which is why the rewording of `On Player` did not reach it on its own.

  Two consequences worth knowing. The level-up's **notes editor is gone from the
  checklist** — it lived inside the confirm, and an editor inside a box you can
  simply untick is a question with no moment attached to it; the note itself is
  untouched and still written from the Collection's character page. And
  `_redeem_pending_chests` now holds while `_resolving` as well as while
  `_phase == PLAYING`: a level-up chest banked at the report arrives after the
  phase has already moved to SELECT, and without the second guard it opened a
  RewardScreen over a board still playing the resolve back — the exact
  interruption that block exists to prevent.

- **Eight more wands, and the six board verbs they needed.**

  The `wands` sheet went from four rows to twelve: Cancellation, Death, Haste
  Monster, Invisibility, Magic Missile, Plenty, Polymorph and Teleportation, one
  per rung of the ladder as before but no longer one *each*. Two of the eight
  needed no new grammar — Magic Missile is `deal_damage 1`, and Haste Monster's
  "+1 Speed" **is** the Speed status (`apply_status speed 1 target=enemy`), since a
  second way to make a body faster would be a second thing to keep in step with
  the first. The other six are new verbs: `kill`, `cancel_abilities`,
  `grant_ability`, `split`, `polymorph`, `teleport`, one line each in `GameLoop2`'s
  wand-verbs block and all resolved by one `WandSystem._zap_unit`.

  **A UNIT is anything standing on a cell now** — an enemy and a boss included
  (spec §17). The word used to mean only the player's own bodies, and `units2.0`
  is still the sheet of *those*; what changed is the word, because the content
  started using it. Every wand in the roster is written about a "Target Unit", and
  a player reading "Target Unit is instantly killed" off a card has just pointed a
  stick at the thing they mean.

  **So a boss is a Unit like any other, and these five reach one** — a real
  departure, since a bomb and the D10 both refuse a boss. What is bought with it is
  the one rule that keeps a boss a boss: **nothing but its goal takes its last
  point of Health.** `_damage_enemy` grew an opt-in `boss_floor` that
  `damage_enemy_instance` (the outside-hit path a thrown potion and a zapped wand
  share) is the only caller to ask for, so Magic Missile and Fire chip a boss and
  stall at 1 where they used to be refused outright. The floor is **opt-in and off
  by default** on purpose: the goal hit resolves through that very function, and a
  floor that defaulted on would make a boss unkillable by the one thing that is
  supposed to kill it. **Wand of Death is the single authored exception**, which is
  what its Legendary rung and its one charge are paying for.

- **A conjured body does not queue.**

  `spawn_to_stack` — Scroll and Wand of Create Monster — walked a body onto the
  spawn column like anything else, and a spawn column with a body in every row
  parked it off-grid to wait. That is right for an enemy that ARRIVED with a game
  (it is queuing behind the crowd it came with) and wrong for one somebody
  conjured: the card says a monster is created, and a monster created into a
  holding pen the player cannot see is a charge spent on nothing. A full spawn
  column now falls back to `nearest_open_cell` — the closest square the body's
  footprint fits in, measured from the back of its own lane, ties breaking toward
  the back the way `place_drop` breaks its own. A genuinely full board still waits,
  because there is nowhere for "nearest" to point.

- **One more influence edge**: Muck → Megabonk, from the `connections` sheet.

- **The checklist's status rows nest under their body, and a bonus is armed rather
  than claimed.**

  An optional objective hangs off a BODY, and it was drawn flush with the enemy
  rows — so a bonus on the Maggot read as a top-level objective that happened to be
  listed after it. The `instead` rows, the bonus rows and a boss's nullified
  alternatives are **indented** under the enemy they belong to now.

  And ticking one no longer pays. A bonus **arms** — it says "I did that" and waits
  — and cashes when the enemy it hangs off is cleared, either way: its goal row, or
  the `instead` that clears it the other way (`GameLoop2.arm_bonus` /
  `claim_armed_bonuses`). Paying at the tick let a player bank every optional reward
  on the board without ticking a single enemy, and split one body's two halves
  across two moments. **So a bonus row asks for no confirmation**, which is the
  other half of the same change: the "did you really?" is the safeguard on a row
  that RESOLVES when answered, and an armed bonus has done nothing — unticking it
  disarms it at no cost. The confirm comes back on the enemy's own row, where the
  irreversible thing happens. One ticked against a body that is already down pays on
  the spot, since there is nothing left to wait for.

  The waiting question asks `GameLoop2.body_finished_this_game`, not the checklist's
  `answered_rows` — a goal row is never recorded there (`_arm_row` locks it and
  `fulfill` records the BODY), so a bonus that waited on the row would have waited
  forever on an enemy that was already dead.

- **Every chest a game earned shows up on the haul screen.**

  The checklist can pay a chest at any tick — a goal cleared mid-game, a level-up
  taken, a status objective answered — and each one threw a full-screen
  `RewardScreen` over the list the player was working down. Five rows meant four
  interruptions, each hiding the list behind the decision it was interrupting.
  They are the same haul as the drop the game itself pays, so they wait for the
  screen the rest of the haul lands on: `_redeem_pending_chests` holds the queue
  while the phase is `PLAYING`, and `_open_post_game` hands it over on the way in.
  Nothing is lost by waiting — `pending_chests` is run state and survives a save.

- **The dead encounter and D20-event layers are deleted.**

  Two content sets loaded on every boot and were read by nothing. `data/encounters`
  (seven rows), `EncounterData`, its generator and `GameState.encounter_requirement_met`
  were a scaffold for an overworld encounter node that never landed;
  `scripts/events/` (`EventModal`, `D20DieView`), `EventData` and the four ported
  `data/events` rows were the pre-2.0 event layer that Events 2.0 replaced, with no
  scene and no caller. Their art (`images/events`, `images/encounters`) and their
  two test scripts went with them — 25 tests that made dead content look maintained.
  The `encountersold` sheet is still in the workbook if encounters are picked back
  up.

- **Wands — the loot that outlives its own use.**

  A **fifth** consumable, and the first one that is not spent in a single use.
  Four rows from the new `wands` sheet, each with a **charge count**: zapping one
  spends a charge and leaves the wand in its slot, and only the last charge takes
  the wand with it. So a wand asks its question of the **pack** rather than of the
  piece — nine slots, and a Wand of Fire is four Scrolls of Fire you have to carry
  all at once and cannot put half of down. Full design in
  [`docs/wands-design.md`](docs/wands-design.md).

  **It is a gamble like the first three, and what you win is different in kind.**
  An unknown wand hides behind one of the **28 materials** in
  `images2.0/wands_unidentified/` — Oak, Iridium, Runed — and 24 of them are dealt
  to nothing, which is six spares per wand and the widest pile in the project. It
  has to be: with four wands and four materials the fourth would be free the moment
  you knew the other three. And identification covers **every charge**, so the
  first zap is the price of the other five, where learning a potion tells you about
  a bottle you no longer have.

  **The `Type` column is what it wants pointed at it** — `ray` takes an aimed
  square (the thrown potion's picker, reused), `non_directional` fires where it
  stands, and `random` rolls one of the two *afresh every zap*. Exactly one row
  authors `random`, and it is Wand of Nothing: a do-nothing wand that behaved
  identically twice running would give itself away, and a stick that asks for a
  square one zap and not the next is one you cannot rule anything out about. **An
  unidentified wand always asks for a square** whatever its type, or the aiming
  step would leak which half of the roster it belongs to before anything was spent.

  **A wand stands outside Echo Chamber in both directions**, and the two halves are
  one rule — the relic copies pieces that were *consumed*. Echoed, a wand would be
  four effects for one charge. Firing the memory *without* joining it would be
  three free copies of your last pill, once per charge, for the price of one slot;
  nothing else in the pack can pay a relic six times.

  **The Wand of Wishing stops being a relic.** It was an `Usable, 1` item with the
  same "obtain any item" effect, and having it in two kinds at once would have
  meant a run could hold a relic and a piece of loot that are the same NetHack wand
  under two different rules. The item row, the `.tres` and the art are gone; the
  full-catalog picker it opened is untouched and the wand hands back a request that
  lands on it. One consequence worth knowing: **no item is `overworld_usable` any
  more** — the flag is still real and still right, and has simply run out of
  content twice now, since Ride the Bus went the same way to become a card.

  **Anything that charges items charges wands, and says so.** The `charge` op draws
  from `GameState.chargeable_things()` — every charged relic plus every wand with
  room in it — and 48 Hour Energy's card was reworded to "Chargeable **Items and
  Wands**", because a pill that promised items while quietly topping up a wand is
  the card lying. What does *not* reach them is the per-game `charge_all_items`
  tick: a relic's bar refilling on its own is what makes it a relic, and a wand
  that topped itself up every game would be an infinite one with no reason ever to
  spend its last charge. The charge line also names an unknown wand by its
  **material**, since charging it is not the gamble and should not identify it for
  free.

  Beating a game now pays an even **five-way split**. The Identify tenth did not
  move.

- **Bleed, Stun, and the Web tile — the two statuses whose clock is the board.**

  Every status before these two either never depleted or depleted by having a side
  *completed*. **Bleed** and **Stun** deplete by something *happening*, which is
  what the Decrease column's two new values mean: `On Trigger` sheds a stack when
  the body **attacks**, `Each Turn` sheds one at the end of every **turn** it takes.
  On the player both mean **per game** — the player neither swings nor takes turns,
  the game *is* their turn — so one column carries a rule for each end of the
  board, and a duration is shed by *elapsing* where a `clause` is shed only by
  being satisfied. A game you lost still spends a stack.

  **Bleed rolls once per stack rather than once for X**: three Bleed is three coin
  flips for 1 damage each when the body swings, not one flip for 3. A debuff the
  player is meant to want to shed should bite little and often; a single roll for X
  does nothing four games running and then takes a run. It goes through
  `_damage_enemy`, so a body that bleeds out on its own swing pays out and fires its
  death abilities exactly as one killed by a bomb does — and it swung first, which
  is the honest ordering. The stack wears off whether or not the roll bit, because
  **swinging is the trigger**, not the coin flip.

  **Everything that stuns anything is this status now, and the board's own counter
  is gone.** `entry["stun"]` had been "loses its next turn" since Scroll of Scare
  Monster shipped, so Stun the mechanic and Stun the status sat side by side doing
  one job under one name with two countdowns, two save fields and two ways to be
  drawn. `GameLoop2.stun()` applies the status, `is_stunned` asks the `skip_turn`
  flag and nothing else, `Decrease: Each Turn` is the only clock, and `_turns_owed`
  reads the stacks; a save written before the change folds its counter in on load.
  A stunned body is drawn like every other status holder — its own art in the strip
  under the token, **no ❄ badge and no pip of its own** (the token still cools
  toward blue, which is a property of the token rather than the same fact twice),
  and the snowflake is out of the subsetted fonts with it. Two consequences worth
  knowing: stunning a body now hands it Stun's **enemy side** as well, so Scroll of
  Scare Monster is "skip its turn AND open a chest reward on it"; and Sticky Bombs'
  `bomb_stun` is **deleted** rather than left unauthored — the field, the
  `GameState.bombs_stun()` reader and the `_explode` branch are gone, and the item
  generator refuses the token out loud pointing at `bomb_tile web`.

  **The Web tile is the first whose clock is measured in bites.** +1 Stun to
  anything that enters or starts its turn on it, and it goes out the moment it
  catches something — `Until Triggered`, which is not "1 Game" written differently:
  a web nobody steps in is still there three games later, and a fire nobody steps
  in is not. **Sticky Bombs lays it**, which is what the item's own card has said
  since the sheet was rewritten while its effect cell still set the ad-hoc
  `bomb_stun` flag. It reaches Stun through the tile layer like everything else now,
  and `bomb_stun` is gone entirely — see above.

- **An event stops drawing machines it did not spawn, and a hover stops smearing
  small art.**

  Two things the cards work turned up. **`EventModal2` drew `ObjectSystem.live`
  outright** — every machine standing at the game, not just the ones the event put
  there. The filter existed, but only on the way out (`clear_spawned_since`), and
  that was indistinguishable from correct for as long as an event was the one
  thing that could put a machine in front of you: `_objects_before` was always
  empty. Temperance breaks the tie — a Blood Donation Machine spawned during a game
  is still standing when that game's event opens — and Whispering Hollow, a hollow
  of dead trees, was drawing two blood machines inside it. `_event_objects()` is
  `live` minus what was already here, by reference, the same test the teardown
  uses.

  **`HoverCard` built its thumbnail by hand** with the same three properties
  `UITheme.crisp_tex` sets and one it doesn't: `apply_crisp`, which switches a
  texture drawn LARGER than its own pixels to nearest-neighbour. So the hover was
  the single place in the game where small art got linear filtering. Pills and
  potions had been quietly wearing it; the card faces are 14x18 in a 44px box — a
  2.9x upscale — which is where it stopped being subtle. One call, and every hover
  in the game gets the rule the rest of the UI has always had.

- **Cards — the loot you can read.**

  A fourth consumable, and the first one that is **not a gamble**. A scroll, a
  pill and a potion each sell the same thing — spend it to find out what it was —
  and three variations on that question is two more than a run needs. A **card**
  is one use, no identification, no Preference, and what it does is printed on it.
  Thirteen of them, from the `cards` sheet, with faces in `images2.0/cards/`.

  **What a card withholds is which card it is, and only on the floor.** Lying on a
  battlefield square it is face down: it draws its **deck's icon** — Major Arcana,
  Playing Cards, the Ironclad's rares — and its hover names the deck and stops.
  Five icons over thirteen cards — two decks of five, three of one — so a face-down
  arcanum or playing card narrows the guess to five without answering it, and the
  three lonely decks name theirs, which `test_card_system.gd` pins on purpose. Pick it up and it turns over for good. That makes the
  floor's question *"is a Major Arcana worth a slot"*, which is a real question
  with three arcana doing three unrelated things, and it is the only place in the
  build where a piece of loot is a chest again. The two sides are
  `LootSystem.art_texture(entry, face_up)`, **false at exactly three call sites**
  — the token, its hover, and the drag preview, that last one because without it
  drag-and-cancel is a free look at every card on the board — and true everywhere
  else. It is a parameter rather than a field on the entry: "face down" is a fact
  about *where the card is*, and an entry carrying it would have to be flipped by
  every drag, eviction and swap.

  **Loot income is an even four-way split now**, 25/25/25/25. Cards are the least
  dangerous kind, which is the obvious argument for a smaller share — and a smaller
  share is exactly what would make the run's one legible piece of loot the one it
  rarely sees. The Identify tenth did not move: a quarter of every drop is now a
  kind Identify has nothing to say about, and the run that needs the scroll is the
  run holding four unknown capsules, whose odds should not depend on how many cards
  it happened to draw.

  **Temperance stands a Blood Donation Machine under the board.** It names the
  machine outright rather than rolling one off a tag — an arcade is a room full of
  whatever cabinets it has, a tarot card is a promise about which one you get — and
  it goes through `ObjectSystem` like every other spawn, so the machine mounts
  **where a hub's shop mounts**: on the page, under the battlefield, blocking
  nothing. Not a popup. That means it is pressable **while a game is in play** (the
  right column is built once, not per phase) and it is gone when the run travels
  on. One repair was needed: an event modal owns the screen while it is up, so
  `_sync_object_panel` takes the panel down when `objects_changed` fires during
  one — and the modal's own cleanup is such a fire, with nothing emitting
  afterwards. A machine standing at the game *before* the event was left living in
  `ObjectSystem` with no panel to press it on. `_on_event_finished` asks once more.

  **Barricade and Ride the Bus stop being relics.** Both were tagged `card` in the
  items sheet all along; their rows are deleted from `items` and their `.tres` from
  `data/items2.0/`, and the `bank_shields` item keyword goes with them, Barricade
  having been its only author. Barricade **changes meaning** in the move: the relic
  banked every resolved game's leftover Temporary Shields forever, and the card
  arms the **next** game's and is then spent. `GameState.banks_shields()` is still
  the only reader — a run flag instead of the inventory — so `GameLoop2.beat_game`
  gained one line, disarming the flag **outside** the `shields > 0` branch: a game
  that ended with its cover already broken is a game the card was there for.

  The rest of the roster: three teleports (**Ride the Bus** to a Deckbuilder,
  **The Hermit** to the nearest hub with ties drawn between rather than resolved by
  array order, **The Fool** back to where the run began), all three now one move
  with three pools in `Overworld2.card_teleport`; the three **twos**, one
  `double_stat` op with a `floor=` for "if you have none, gain 2 instead" — and no
  floor on 2 of Hearts, because a run at 0 Health is a run that is over; **Queen of
  Hearts**, whose +1-to-+20 rolls through `Stats.roll_range` so Luck reaches it and
  whose line says what *landed* rather than what was rolled; **Ancient Recall**,
  which *offers* three more cards rather than granting them into a pack that holds
  nine; and **? Card**, which copies a USABLE relic's effect and spends none of its
  uses — charged actives are deliberately not in the picker, since a charged
  relic's cost IS its bar.

  Cards go through `LootSystem.use_loot` like every other kind, so **Echo Chamber
  replays them** and the used-memory remembers them. They are absent from the
  discoveries fold on purpose: a run learns nothing about a card, and "Cards: 13 of
  13" would be a record of the player having read the Collection. The Loot tab
  gains a fourth sub-tab showing **both sides** of each card, the dev panel gains a
  Cards grant, and `test/test_card_system.gd` covers the lot.

  Two flaky tests were fixed on the way through, and two more were run down and
  found to PREDATE this work (measured against a clean worktree of the same
  commit, and now written up in CLAUDE.md): the 720p fit test with three machines
  under the board has nine pixels of headroom and loses them when the run's
  checklist wraps a line, and `test_enemy_abilities`'s spawner pair drops one or
  the other depending on where the global RNG stream has got to (three of its
  tests have been seen to drop, all of them abilities that need a free square).
  Neither is a card.

  Four were fixed, all of the kind CLAUDE.md warns about.
  `test_the_token_wears_the_loot_s_own_art` rolls a random piece of loot and
  asserted the floor token drew *the pack's* picture — true for three kinds and
  deliberately false for the fourth, so it failed on about one run in four once
  cards were in the pool; it asserts the FLOOR's picture now, which is what it was
  ever about, and a card-specific twin covers the mask. The other three
  (`test_a_boss_wears_its_portrait_on_both_checklists`,
  `test_an_ordinary_follower_wears_its_portrait_too`,
  `test_a_missed_goal_leaves_both_bodies_following`) all count bodies or portraits
  either side of a report without disarming the board, so a spawner taking its turn
  in between makes the second count something the first could not have known about.
  All three are about the SCREEN and the loop rather than about abilities, which is
  exactly when `_disarm_board()` is the answer.

  New: `scripts/resources/CardData.gd`, `scripts/autoload/CardSystem.gd` (autoload
  #24), `tools/generate_card2_tres.py`, `data/cards2.0/`, `docs/cards-design.md`.
  Sheet work: `tools/_cards_effect_cells.py` (the 13 Effect cells, plus two `Image`
  cells that named files not on disk — `VITheHierophant` → `VTheHierophant`, `?Card`
  → `QuestionMarkCard`) and `tools/_items_drop_card_relics.py`.

- **Strength and Dexterity ask for as much as the game in front of you allows.**

  Both hang a number on whichever game the run likes, and plenty of real games
  cannot supply it. **Strength** wanted the difficulty raised X times, which is
  not a thing you can do in a game with no difficulty selector — it now reads
  *"the difficulty is increased X times **or as much as possible**"*, on both
  sides. **Dexterity** already had the equivalent escape, added a moment ago as
  *"or all the game's bosses, whichever is fewer"*, and that was the longest
  clause on a checklist row that has to stay glanceable: it says the same thing
  in three words now, *"X or all bosses without getting hit"*, because the
  "whichever is fewer" is what the *or* already means. The plural fork
  (`[boss was|bosses were]`) goes with it — "X or all bosses" is plural at every
  stack count. Strength's prose also loses the typo it has carried from the start
  ("difficuly").

  Edited in the `statuses` sheet via
  `tools/_statuses_as_far_as_the_game_allows_setup.py` and regenerated, prose and
  effect columns together.

- **The goal's add-ons are coloured rows, the source rides beside the cover, and
  Rodney's level-up stops promising the same Health twice.**

  **What a status adds to a goal is a row of its own, in red or green.** The goal
  line read *"Defeat 10+ bugs and you must beat 2 bosses without getting hit or
  instead skip or trash 3 items/upgrades"* — three different things joined by two
  conjunctions, in one colour, saying nothing about which of them makes the goal
  harder. `GameLoop2.goal_addons_for` now hands the parts over separately
  (`{status, stacks, games, kind, source, required, joiner, text}`), and
  `UITheme.addon_row` draws one: indented under the goal, led by the status's own
  symbol with its clock badge, RED when it is a condition **added** to the goal
  (a buff on the body, a clause on you) and GREEN when it is **offered** — the way
  out a Burn opens, the optional bonus hanging off an enemy. The game-choice modal
  and the enemy card both draw the rows; the offering's hover line has only the
  one line, so it tints the same words in place. `goal_text_for` is written from
  that same list now, so the sentence and the rows cannot drift. On the enemy card
  this also ends a duplication: the goal line already carried the way out, and the
  card then repeated it underneath — in gold, the colour it uses for the goal
  itself, so the one line saying the goal need not be done at all read like part
  of it.

  **The source sits beside the cover.** It was a band of its own under the game's
  facts, four lines deep in a column that has none to spare, while the cover — the
  one thing on the popup the player has already seen — stood in the middle of the
  column with dead space either side. They are one row now, art on the left and
  the evidence beside it, so the source costs the column the height of the cover
  and nothing more. The cover shrinks to 112x150 to pay for the width, the type
  sizes in the block step down to match, and the address elides harder (34 chars,
  the whole of it on the hover and behind the button). A game with no art in the
  sheet still gets the band.

  **Rodney's level-up says "+1 Max Health and +1 Loot".** It read "+1 Max Health,
  +1 Health, and +1 Loot", which lists the same point of Health twice:
  `GameState.apply_level_up_stats` heals a `max_hp` gain by the amount it granted,
  so raising the cap already hands the Health over. Edited in the `characters`
  sheet via `tools/_characters_rodney_maxhealth_setup.py`.

  **And the generator that writes him was quietly wrong.** `parse_reward` in
  `tools/generate_character2_tres.py` had no `Loot` branch, so regenerating
  characters rewrote his `level_up_reward_type` from `&"loot"` to `&"none"` — a
  level-up paying a stat and nothing else. The .tres in the repo was right and the
  generator that is supposed to produce it was not, which is exactly the failure
  CLAUDE.md warns about. It reads `+N Loot` now, before the chest and scroll
  branches so a reward naming both cannot be filed as the narrower one.

  **One flake fixed on the way past.** `test_fulfilling_a_follower_goal_defeats_and_drops_it`
  counts bodies across two reports without disarming the board, so a spawner
  ability (Carcass lays one, Obscura makes two) put a third body on the stack and
  failed it on the handful of enemies that have one.

- **The run keeps a record of what it has done, Dexterity stops asking for bosses
  a game does not have, and the card says who inspired whom.**

  **A ✓ button at the head of the checklist opens everything the run has
  completed.** The checklist is a list of what is still *owed*: an answered row
  locks, sinks under the open ones, and goes entirely when the game is handed in
  (`GameLoop2._clear_game_record`). That is right for a list read to decide what
  to play for, and it left a run eight games deep with no record at all of the
  work behind it — the panel saying "three things to do" and nothing about the
  twenty already done. On a game played entirely on the honour system, being able
  to show its working is not a decoration. Every confirm now also appends to
  `GameLoop2.completed_goals` (`{kind, text, game}` — the row's finished sentence,
  because the status may have expired and the body may be off the board by the
  time anyone reads it), which lives for the RUN, rides the save, and goes back
  with a turn's snapshot the way `answered_rows` does. The new
  `CompletedGoalsPanel` is the graveyard's twin: grouped by the game each line was
  done at, newest first, tinted by kind, and read-only, since everything in it has
  already resolved. The button carries the count, because "17 done" is worth
  pressing and "0 done" answers itself — and it is styled down to the caption's own
  line, since the overworld's left column had three pixels of slack and a default
  Button wanted ten.

  **Dexterity takes all of a game's bosses when the game has fewer than X.** Its
  goal asked for *"X bosses beaten without getting hit"* — a fine ask on a game
  with a boss rush and an impossible one on a game with two bosses in it, and the
  player has no say in which game the run hangs the status on. At three stacks it
  was simply dead on most of the library. Both sides now read *"…or all the game's
  bosses, whichever is fewer"*, which is true at every stack count including one.
  Edited in `statuses` via `tools/_statuses_dexterity_bosses_setup.py` and
  regenerated, prose and effect columns together.

  **The evidence for a connection is on the card you are deciding from.** The map
  is a claim — this game influenced that one — and the sheet has carried the
  source for every edge all along (`GameData.influence_sources`). It could only be
  read in the Atlas, by opening the star chart, finding the right line and clicking
  it: three deliberate steps away from the one moment the claim is interesting,
  which is while looking at a game and deciding whether to walk to it.
  `GameChoiceModal` now ends its game column with a **SOURCE** section for the ONE
  edge the choice would travel — who inspired whom in the direction the sheet
  authored it, the sequel / same-developers flag when there is one, and the
  evidence itself: a link gets a button with the address under it, a note like
  *"game credits"* is shown as written. It names the **map's** games, not the
  card's, so a transmute cannot credit its replacement with somebody else's
  influence, and the section is absent rather than empty when there is no edge to
  describe.

- **The bus runs on the roads, the teleports work with a game in play, and the
  arrival card says outright that you were moved.**

  **Ride the Bus only stops at games ON THE MAP.** `teleport_to_type` drew from
  `Data.all_games()` — all 854 of them, the entire catalogue. The run's map is one
  connected component (`RunGraph._prune_to_main_component`), and everything else is
  a game this run cannot walk to: landing on one left the player on a node with no
  edges, in a game whose offering is empty and whose only way on is another
  teleport. Transmute is the verb for reaching off-map games, and it reaches them
  from a slot that stays on the route. `RunGraph.is_off_map` is the bus's whole
  filter now — the same question the Scroll of Teleportation asks by taking its
  pool off the Amulet's BFS — and "no *type* game on the map to reach" is said out
  loud rather than no-opping.

  **Every teleport works with a game in play.** Loot always could — `LootGrid.locked`
  holds the pack still, it does not stop a spend — but an ITEM could not:
  `PackStrip.fires_while_reporting` held every non-charged active back until the
  game was reported. Right for an ordinary Usable, which wants an event around it;
  wrong for an **overworld active**, where `overworld_usable` marks an item whose
  effect needs the map (Ride the Bus moves the run, the Wand of Wishing hands you
  any item in the game) and the map is mounted for the whole of a game being
  played. The one item in the pack that can get you off a game you cannot beat was
  refused for exactly as long as you were stuck on it, with *"finish reporting this
  game first"* as the reason. Both fire from any screen now, and that tooltip is
  only shown when the report is genuinely what is holding an item back.

  **The arrival card says you were teleported.** It carried a small gold line under
  the title, which sat between a title and a cover and read as flavour — and the
  card is otherwise identical to the one the offering opens, same cover, same
  enemy, same route, so a player who reads it after a scroll had no way to tell
  they had been moved at all. It is a bordered banner across the top of the card
  now, in the teleport's own purple, saying it twice over: the headline that you
  have been teleported and that this is the game you are playing now, then the
  teleport's own sentence underneath. Ride the Bus's line carries the escape half
  too ("You walk out of the game. Rode the bus to…"), which only the scroll used
  to say.

  **Three latent test flakes, surfaced and fixed.** Adding tests shifts every
  later random draw in the file, and three assertions turned out to be only
  *usually* true. `test_a_strength_stack_is_felt_on_the_players_health` and
  `test_an_enemy_that_walks_onto_the_grid_reads_as_having_moved` both stood a body
  on the front line and expected a swing or a step — which since §7.6 an ability
  can spend the whole turn instead of; both disarm now, and the Strength one sums
  every body that will swing rather than only `stack[0]`, since a report can walk
  an escort on beside the goal-enemy. `test_saying_no_to_the_tick_throws_the_note_away_with_it`
  asserted an enemy note was empty afterwards without checking it was empty
  before: `GameStats` is a cross-run file store that `after_each` does not wipe,
  so the test above it could bank a note against the same (game, enemy) pair
  whenever the random offering handed both tests the same one.

---

- **A teleport lands you in the game, the escape gate counts kills, the header
  says what level you are and carries the map, and Rodney's level pays loot.**

  **A teleport puts you IN the game it drops you on.** It used to land the run in
  `Phase.SELECT`: a fresh offering was drawn around the new node and the game you
  had been dropped onto was one more card you were free to walk past, which made
  every teleport a free re-roll of the offering rather than a move.
  `Overworld2.arrive_at_game` commits instead, exactly as `pick` does — the
  destination's enemy is rolled (a boss if it is a boss round; a scroll is not a
  way to skip one), the escort comes with it, the selection shields are granted,
  and the phase goes to `PLAYING`. Every teleport goes through it: the Scroll of
  Teleportation and the Telepill (`loot_teleport`) and Ride the Bus
  (`teleport_to_type`). `travel_to_game`, which still lands in `SELECT`, is left
  with the two moves that are about position rather than about a game — the
  returns from a `play_game` detour, and the dev panel's jump.

  **With the card on top of it.** Committing without a word drops the player onto
  a board with a body already walking at them and no idea what game they are
  looking at, so the arrival raises the same `GameChoiceModal` the offering opens
  — cover, type, the enemy and its goal, the shields, the road on from here — in a
  new `arrival` mode: a gold line saying how you got here ("Teleported to X — 4
  steps from the Amulet"), no *Back* button, and one button that only takes the
  card down. **The commit happens first and the card is a briefing, not a
  question**, because a dismissible question would leave the run standing on a
  game nobody committed to with no offering drawn. It sits on layer 121, under
  everything the game you left still owes — the `PostCombatScreen` (128), its event
  and a boss notice (123) — so those are read first and the arrival is the last
  thing on screen when they are done: the closing words of one game, then the
  opening words of the next.

  **The escape gate counts BODIES instead of clearing the board.** The third door
  out of a game you cannot beat used to be an empty stack, on the grounds that
  nothing left on the board means nothing that can ever open the hit gate. True,
  but it asked for the wrong thing: on a stack of six it is unreachable and on a
  stack of one it is a single goal, so the same door cost anywhere between one kill
  and a whole board depending on something the player never chose — and a board
  emptied with BOMBS opened it having beaten nothing at all. It is three defeated
  bodies now (`Overworld2.ESCAPE_AFTER_DEFEATS`, counted per game by the new
  `GameLoop2.defeated_this_game`): a fixed price, reachable on any board including
  the one that will not stop growing, and one a bomb cannot pay because a bombed
  body never reaches `_defeat`. It rides the save and the attempt undo like the hit
  gate does, and the line under the button reads "*Beat 3 Enemies*", counting down
  to "*2 more*" as they fall.

  **The header says what level the character is.** Everything a level pays is
  spread across the board, the pack and the verb chips — the level itself was the
  only thing that could say *you have grown* in one glance, and the run screen never
  wrote it down anywhere. "Lv. 1" now rides the character chip beside the token,
  which is what makes it read as the character's level rather than a number adrift
  in the header. A character authored without art keeps the chip for it now instead
  of losing the whole frame.

  **…and carries the Map, immediately left of the menu.** There was a 🗺 button on
  the offering panel and it stays there — it is the one the mouse is nearest when a
  routing decision is open. What it could not do is answer the question from inside
  a game: the offering panel is put away the moment you commit, and *where does this
  game leave me* is worth asking hardest while standing on the board deciding
  whether to keep grinding or take the door out. The header's copy rides the same
  layer Health does, so no modal and no scroll position can put it away, and it
  flags no offered cards while there is no offering to flag.

  **Rodney's level-up pays LOOT.** The sheet wrote it as "+1 Scroll", which is
  narrower than a piece of loot was ever meant to be: loot here is three things,
  and every other place a run hands you one rolls which of them it is. Naming the
  scroll made the one character whose level pays loot the one who could never be
  paid a pill. The `characters` sheet cell, `data/characters2.0/rodney.tres`,
  `GameState.grant_level_up` and `generate_character_tres.parse_reward` all say
  `loot` now — the kind-blind grant `add_loot` already implemented — with
  `tools/_characters_rodney_loot_setup.py` as the sheet surgery that did it.

---

- **Six passes over what the screens say: the distance on every card, the hover
  line, Ranged (N/A), the Fallen panel's wheel, sorting by ability, and one
  door fewer onto the Atlas.**

  **Every offered card says how far the Amulet is.** The distance was on the
  *start* cards and then nowhere: from the second choice on, a card said which
  **way** it went (`route_note`, and only once it had been opened) but never how
  far there was left to go — the number the whole run is counting down.
  `OfferingCards._make_choice_card` now carries "*N* games away from the Amulet"
  in its own row, under the 🏆/🛒 flag and above the cover, because it is read
  while the row of covers is being scanned and not after one has been opened. It
  says "the Amulet" rather than naming the game (`Overworld2.amulet_distance_text`)
  — the card is 150px wide and the tooltip names it — and the row is blank on the
  Amulet's own card, where the flag a line above has already said it.

  It is **paid for out of the badges above it**, not out of the page: the 🏆/🛒
  flag and the ⚡ `+1 DASH` badge were two stacked rows of `BADGE_LINE`, both blank
  on most cards, and they share one line now. The overworld fits its 720p canvas
  with about two spare pixels on its worst page (a hub's shop under the board), so
  a third row would have gone straight through `_assert_fits` — and did, by 28px,
  before the badges were merged. Side by side the two badges are 139px of the
  card's 160 at their widest, and the distance line is one line at 10px rather
  than the badges' 11 because at 11 its longest sentence (172px) wraps and takes
  the saving straight back.

  **The hover line under the offering stopped repeating the game's name.** It
  opened "`Spelunky  →  …`", which is the one thing on that line the player
  already has: their mouse is on that cover with its title printed underneath.
  The line is one line wide and the goal is the half that gets truncated, so the
  name was being paid for out of the only fact there that isn't already on
  screen. The stay-or-return pair (§10) keeps its names — there the game *is* the
  answer.

  **Ranged (N/A) says "any range".** The sheet writes `N/A` where a Psychic Horf
  or a Host fires down the whole lane, and the generator stores that as `0`
  (`GameLoop2.strike_range` reads the same `0` and hands back the width of the
  board). `AbilityData.describe` substituted it into "Can Attack from X tiles
  away" and printed **"Can Attack from 0 tiles away"** — the rule inverted, a
  sniper claiming it could not reach anything. It now returns "Can Attack from
  any range — no square on the board is out of reach" for that case, and a
  bracketed range still quotes its number.

  **Scrolling the Fallen is not dismissing it.** `GraveyardPanel` closes on a
  click on its dimmer — and a mouse *wheel* is an `InputEventMouseButton` too. So
  once the list stopped scrolling (the bottom of a long graveyard) the wheel fell
  through to the dimmer and shut the panel under the player mid-read. Only the
  three real buttons dismiss it now.

  **The Collection sorts enemies and bosses by ability.** An ability is the one
  thing about a body that isn't a number, and "which of these has a trick" is the
  question the roster is browsed with — the tab could sort by every number it has
  and not by that. The new **Ability** sort puts bodies carrying more of them
  first and leaves the plain ones at the bottom in A-Z.

  **The main menu's Atlas button is gone.** The star chart is still opened from
  the two places that need it — the Collection's Games tab draws the catalog as
  its constellation, and Run History lays each route over the sky. A third door
  onto the same screen, in the menu column directly beside the Collection that
  already contains it, was a row of buttons for no more game.

- **Four balance and legibility passes: Identify's drop rate, the ability mark,
  Anchor's wording, and Burn eating your scrolls.**

  **Identify is a flat 10% of every drop, and is out of the scroll pool.** It was
  an ordinary Common carrying a `find_weight` of 1.25 (potions-design decision
  #20) — 1.25 draws to every other Common's 1. Behind the three-way kind split and
  the rarity ladder that came out at roughly one drop in forty, which is far too
  rare for the scroll whose entire job is telling you what the *other* two
  alphabets are: a run that never finds one plays the pill and potion layers
  blind. `GameState.roll_loot_entry` now takes the tenth off the top before the
  kind is chosen, and Identify authors a `find_weight` of **0** — which
  `Data._pick_by_find_weight` reads as *never*, so the ordinary roll cannot also
  produce it and turn the tenth into an eighth. The sheet says so in prose ("Not
  rolled with the other scrolls: 10% of every loot drop is this one instead") and
  `generate_scroll2_tres.parse_find_weight` reads the 0 out of it, the same way it
  used to read the 1.25. An explicit `pill` or `potion` grant is untouched: "10%
  of drops" is about what the run *finds*, and an item that promises four pills
  still pays four pills.

  **The ability mark is red, and bigger.** The `!` on a body with an ability
  (§7.6) was 11px in the same warm amber as the ❤ and ⚔ badges it shares a corner
  with, which made it read as one more number on a corner full of them rather than
  as the warning it is. It is now red at 15px — a `!` is one stroke wide, so it can
  carry the points the stat badges could not. The "⚠ PREDATORY SCENT" turn banner
  kept the amber under its own `HUNT_BAND` const rather than borrowing this one.

  **Anchor says "At the start of combat".** Its `game_selected` trigger already
  fires at the moment you commit to the game you are about to go and play, which
  is this game's start of combat (§3.2) — the card's words were describing the
  menu action instead. Wording only; the trigger is unchanged.

  **Burn eats the paper you are carrying.** Every Burn that actually lands on the
  player now has a **25% chance to destroy one random carried scroll**
  (`GameState._burn_a_carried_scroll`, spec §13.1). Rolled once per application
  rather than once per stack — Scroll of Fire's `+3 Burn` is one fire, not three
  chances at one — on the gain only, and only on a gain that moved the number, so
  a decay and a fourth stack the `Max: 3` ceiling eats both set nothing alight.
  Scrolls and not loot generally on purpose: a pill is a capsule and a potion is a
  bottle, and this is the first rule that tells the three alphabets sharing one
  nine-slot pack apart while they are still *in* the pack. It gives Burn a cost
  felt the moment it lands rather than only at the next checklist. The toast names
  the scroll by the mask the pack draws, so an unread one burns as "ZELGO MER" and
  you are left one mystery lighter with no idea which one it was.

- **Enemies get abilities: 28 of them, a ⚠ on the board, and a boss that comes
  back twice.**

  Health, Damage, Size and a goal say what a body is *worth* and how much board it
  takes up. None of them say what it **does**. Every enemy on the roster walked one
  column a turn and hit you when it arrived, and the whole of §7.3's footprint
  machinery and §7.4's turn ladder was aimed at bodies that were all the same body
  with different pictures on them.

  The new `abilities` sheet is 28 rows and the `Ability` column on `enemies` /
  `bosses` hangs them on the roster. **Full spec: `docs/games-first-redesign.md`
  §7.6.**

  **The catalogue is data and the behaviour is code**, which is the one place in
  this project those come apart. `data/abilities2.0` (`AbilityData`) owns each
  ability's name, type, argument shape and sentence, generated off the sheet like
  everything else, so the wording a player reads stays upstream. What one *does*
  is written once in `GameLoop2`, because an ability reaches into the turn
  resolver, the mover, the spawner and the death path at once — more than the
  per-row effect string `tiles2.0` uses could carry. The seam that keeps that
  honest is a test: a row added to the sheet with no implementation fails the
  suite rather than shipping as a promise on a card the board never keeps.

  **The column's grammar is paren-aware.** `Ranged (2), Fireproof, Infliction (1,
  Burn)` is three abilities and `Split (2, slime tag)` is one with two arguments —
  a plain comma split gets both wrong in opposite directions. An omitted count is
  1 (a bare `Hexer` is one curse); an omitted grid range is 0, which means
  *unlimited*. Opposite defaults for the same empty cell, which is why the slot is
  read rather than the blank.

  **One action per turn, and now that applies to the abilities too.** A Ranged
  body that shoots from four columns back does not also close — the mover used to
  run over everything that had not reached column 1, which would have let a sniper
  arrive at twice the rate the ladder says anything can. Intents (Ritual,
  Defensive Stance, Illusionist, the two spawners, Melee Ally Buff, a thief's
  getaway) spend the whole turn as well.

  **Things worth knowing before they happen to you.** *Devour Whole* ends the run
  on a hit that lands — a shield stops the instance and therefore stops that,
  which is the only answer and past one nothing else matters. *Bolster* is a live
  aura rather than stacks handed out, so killing the Bishop strips the whole board
  at once. *Theft* takes something real — gold leaves the purse, a relic leaves the
  inventory and stops working — then turns and **runs for the back edge**, and off
  the board it goes with the haul unless you put it down first; both thieves got a
  new **Agile** ability so a getaway can slip a lane, which is the one exception to
  §7.3's rule that enemies never change lanes. *Invisibility* draws nothing at all:
  no body, no badge, no hover, and its checklist row lights no square — the goal is
  on the list because you were told what walked on, not where.

  **A summoned body is an ordinary body**, goal and payout included, so a spawner
  is printing threats and rewards at the same time and which it turns out to be is
  down to whether you keep up. **A body killed by another body pays nothing**,
  which is the bomb's rule: a Ruthless boss eating your stack is a mercy, not a
  farm.

  **The death hook hangs off the damage resolver, not off `_defeat`.** `_defeat` is
  the drop path and a bombed body never reaches it — but a bombed Guillatina still
  owes the board its next phase, and a bombed Spike Slime still splits.

  **Bosses can be several bodies deep.** The boss sheet's `Notes` column became
  `Phases`: `Goal Type` and `Goal` are read as `/`-separated lists and `File` as a
  comma-separated one, so one row carries three goals and three portraits.
  Undying steps between them, bringing the boss back at the rightmost column at
  the start of the *next* game — a whole game of respite, which is the only thing
  separating a three-phase boss from a body with three times the Health.
  Guillatina is the first, and its art resolves at all now: the `File` column
  spelled it `Guillatina*` for pictures that are on disk as `Guillotina*`, so that
  boss had been generating with no image.

  **On screen.** An **exclamation mark in the top-right corner** of any body that
  has one, sharing its row with the ▸ selection marker rather than fighting it for
  the corner (a bare `!` there, ⚠ everywhere the mark gets a line of its own — at
  11px on a 46px cell a warning triangle is a smudge). The
  **hover names every ability and what it does** — which is where an *Illusion*
  gets named, because an illusion that reads like an ordinary enemy is a goal
  somebody will go and spend a real evening on. The **card spells them out** in an
  ABILITIES panel. And **☠ Fallen**, beside Push and Bomb: everything you have put
  down this run, click one for its card, write a note on one and it files against
  the (game, enemy) pair in the same store the Atlas's notes use. It is the same
  list a Necromancer raises from, so it is a forecast as much as a scrapbook.

  **The spreadsheet's sheets lost their `2.0` suffixes** (`enemies2.0` →
  `enemies`, and so on across the board; the pre-2.0 sheets they displaced gained
  `old`). Every generator was repointed in the same commit. The output folders did
  not move.

  **Two long-standing test flakes went with it**, both the same shape and both
  found by this change rather than caused by it: `test_gameloop2`'s escort test
  asserted the bare spawn column, which is only where a **1x1** escort lands
  (§7.3 puts a body's *rightmost* cell on the back column, so a two-wide one
  starts a column in), and several `test_overworld2` / `test_statuses` tests stood
  a randomly-rolled body in the front column and assumed it would swing. Both were
  only *usually* true. See CLAUDE.md's note about varying failures — this is
  exactly that, twice.

- **Shields break where you can see it, bosses stop arriving alone, and the hover
  stops narrating the board.**

  Four things, all of them the same complaint in different clothes: the screen was
  saying things it had already shown, and not showing the one thing that mattered.

  **The shields break on screen.** The run spends them before the board draws a
  single frame of the resolve, so the row over the hero simply emptied between the
  press and the animation — the one thing a shield exists to do was the one thing
  never seen happening. For the length of a playback the row is now the
  *playback's* (`_shields_shown`, exactly the trick the Health line has always
  played), and each blow the loop marked `blocked` swells and fades one sprite as
  its damage number lands, Temporary ones first. The counts come from the caller,
  snapshotted before the resolve: reporting a game expires every Temporary Shield
  whether or not anything broke one, so what is left afterwards says nothing about
  what was standing when the blows arrived.

  **The header's shields are shields.** They were a `◈` on the end of the Health
  string — the one pool a player meets with no board on screen, drawn as the one
  shape nothing had taught them. Same sprite as the board's now, no clock (these
  never expire), hidden entirely at zero, with the pool's own tooltip on it rather
  than Health's.

  **A boss round gets an escort.** It was the one game that spawned solo, on the
  grounds that a tier change is difficulty enough by itself. What that produced was
  the run's biggest round on its emptiest board — one body, where the ordinary game
  before it had two — so the capstone read as a *quieter* game with a bigger enemy
  on it. The escort is an ordinary body out of the round's own type and tier:
  bombable, ordinary gold, one chest tier. Everything that is the boss's stays the
  boss's.

  **The enemy hover stopped counting squares.** "2 lost runs of walking from its
  first strike" and "Waiting off the field" are the board read back to itself —
  the distance IS the column the player is looking straight at, and the lane is
  labelled "off field". The whole timing line is gone; who it is, what is riding
  it and its goal remain, and the full stat block is a click away as it always was.

- **A clock on everything that expires, shields drawn as shields, and the report
  panel put on a diet.**

  `images2.0/general/` is a new folder for art that belongs to no one piece of
  content — symbols the UI itself is written in — and its first two are `Shield`
  and `Timer`. The clock is the run's single mark for *this is going away*: it
  rides the bottom-right corner of every status pip drawn from a borrowed stack
  (the board's hero strip, an enemy's strip, the enemy card, the checklist's row
  marks) and of every Temporary Shield. One symbol, one meaning, every surface —
  `UITheme.timed_art` is the whole of it, and nothing that does not expire wears
  one.

  The hero's shields were glyphs, `◈◈◆◆◆` in a Label, and the difference between
  the pool that stays and the pool that goes was the shape of a character the
  player had to have learnt. They are armour sprites now, permanent ones nearest
  the portrait and bare, temporary ones after them wearing the clock — so position
  and badge say the same thing twice.

  That is what let the **shield column come off the attempt strip**. It was there
  to caption the glyphs; a picture of a shield beside the character it is
  protecting needs no captioned copy in the paperwork, and what the strip still
  owed the player — that a lost run does *not* spend one — moved onto the lost-run
  count itself.

  With that gone, the play panel's **cover and its two verbs are one row**: art on
  the left, and beside it the now-playing line, `▶ Play <game>` and `Lost a run`.
  They were four full-width bands above a checklist that is the reason the panel
  exists, and beside the art they cost the panel nothing but the height the cover
  already had.

  The **goal rows lost their `🗒 Notes` button** the same way. A note about how you
  beat something is written at the moment you tick it, not through a second control
  on a line that is already a portrait, a symbol, a wrapped sentence and a box — so
  the tick's own confirm carries the editor (`ConfirmPanel.ask`'s new `extra`
  slot), saves on Yes and throws it away on No. It is the same (game, enemy) /
  (game, character) note the Atlas and the Collection edit.

  All of which is width and height the left column was holding and no longer needs,
  so the board takes it: `CELL_MAX` 84 → 90, the height budget 360 → 384 and the
  width budget 410 → 470, and the hero portrait is 1.3× a cell (floored at 100)
  rather than exactly one. The grid draws bigger at every tier, the character is a
  character rather than a token, and the page still fits a 720p window with the
  fit tests unchanged.

- **Bash and Transmute are buttons you aim, not paragraphs pointing somewhere else.**

  Both verbs need a target — one specific card out of the offering — and that had
  always been the reason they had no button. The chips under the offering counted
  the charges and their tooltips sent the player off to find the verb elsewhere:
  *"spent from a game's card: click one and press Bash."* So the one surface that
  showed you had a Bash could not spend it, and the surface that could was
  `GameChoiceModal` — the popup for deciding whether to **travel** somewhere, which
  is opened dozens of times a run by players who never meant to spend anything, and
  which carried two destructive buttons beside its Travel one every single time.

  Dash already had the shape of the answer. Bash and Transmute arm the same way
  now: press the chip and it lights, the row above the offering says what the
  offering has become (`⛏ Bash — click the game you want destroyed:`) with a Cancel
  beside it, and every card is redrawn in the verb's colour as a target. The click
  on a card is what spends the charge. Arming is free and cancelling costs nothing,
  pressing the chip again puts it down, and redrawing the offering for any reason
  drops the aim with it — an aim is taken on a table, and it does not outlive one.

  A **refused** aim keeps the verb up. Bashing the Amulet would end the run's goal
  and bashing the last connected card would leave nowhere to go; both were already
  refused with a line saying why, and `bash_choice` / `transmute_choice` return
  whether they fired so the player who aimed at the wrong card is not also charged
  a re-arm. The Amulet's cover is left in its gold frame under an armed Bash rather
  than lighting up as a target that then argues back.

  The chips also stopped looking like the readouts they are sitting next to: a live
  one is a real button now — filled body, a rim in the verb's own colour, a hand
  cursor — because a row where some rectangles are pressable and the rest are
  labels teaches the player that none of them are.

- **The board holds still long enough to be watched before the verdict lands.**

  `BattlefieldView.animate_resolve` handed back the moment its last tween was
  *scheduled*, and `Overworld2._hold_for_resolve` takes that number literally — it
  opens the end-of-run screen the instant it elapses. Two things were still moving
  at that point. A damage number's tween is sequential (rise, then fade), so it
  lives about **1.7×** the strike beat the schedule budgeted for it, and a killing
  blow is exactly the case with no slide afterwards to cover the difference: the
  number that ended the run was wiped mid-float by the verdict screen. And even
  with the arithmetic right, cutting on the same frame as the last pixel of motion
  reads as a dropped frame rather than as an ending. The playback is now held for
  the longest thing it actually started, plus a short breath to land on
  (`FX_NUMBER_TAIL` / `FX_END_BREATH`). A board where nothing moved still resolves
  instantly — there was never anything to watch.

- **The character is on screen: the full figure by the board, the token in the header.**

  The board drew the character's `icon` beside the grid — the small round avatar
  the combat build stood on a tile — which is a token standing in for a portrait.
  It draws `portrait`, the full figure, and the frame is shaped for it
  (`HERO_ASPECT`): the same width the board's row always gave it, half again in
  height, into room the board already had. The icon is still the fallback for a
  character authored without a full image.

  And the token now rides the **header**, immediately left of Health. The board is
  one panel among several and is covered by every modal the run raises, so for most
  of a run the header was the only thing on screen and it never said whose run this
  was. The report checklist's **level-up row** gets the same token for the same
  reason every other row on that list carries a picture — an enemy's face on a
  Cleared row, the status symbol on a status row — and the level-up row is the one
  row there that belongs to the player rather than to something on the board.

- **The lost-run button says what pressing it costs.**

  It used to say `Lost a run  ⚔`, with the consequence in a sentence off to the
  right: *"Every lost run gives the enemies a turn — your shields stay."* That is a
  rule stated once beside a button pressed forty times, and it reads as page
  furniture within a game or two. The cost is on the button now, on a second line —
  **`+1 Enemy Turn`** — because what a press does is not a footnote to the press.
  The shield pips beside it, which were an unlabelled row of glyphs, are captioned
  **Shields**, and the half of the rule the button cannot say (a lost run does not
  spend one) moved onto that caption's hover.

- **Clicking a piece of loot in the pack opens its card again.**

  The loot window is mounted as a `top_level` child of the page, and `top_level`
  frees a Control from its parent's *transform*, not from its parent's *draw
  order*. The reading card was added to the page after it and so drew above it —
  until the next `refresh_loot_window()`, which unmounts and re-mounts the panel
  and lands it back on top. Clicking a pill does exactly that: the click opened the
  card **and** repainted the window over it, so the card was drawn, immediately
  buried, and the gesture read as doing nothing. Both reading cards (loot and
  relic) go on their own `CanvasLayer` now, which is what `LootDropModal` already
  did when it opened the same card from the post-combat screen — so the two paths
  agree instead of one of them being the lucky one.

- **"Go to Event   (leaving 2 behind)" counts what is actually still on the ground.**

  The post-combat screen's way out warns about loot it is about to bin, and it
  listened only to `LootDropModal.answered` — which fires once, on the way out,
  after the button has stopped mattering. So the count was drawn when the screen
  was built and never again: take every piece on the table and the button still
  warned about pieces already in your pack. The section emits `changed` on every
  take, leave, use and bin now, and the button repaints off it.

- **The IV Bag is usable.**

  It is a `USABLE` with unlimited uses — spend 1 Health, take 1 Gold, as often as
  you like — and it sat in the pack with a Use button that would not press.
  `can_fire_item` gated an ordinary usable behind `can_use_items()`, which means
  *combat scene or open event*, and in the games-first build there is no combat
  scene: the rule had nothing on the other side of it, so the relic was firable
  only during the seconds an event happened to be up. A plain usable now fires
  wherever the player is standing. `overworld_usable` still means what it meant —
  the marker for an active whose *effect* needs the map (a jump, a teleport, an
  obtain) and would no-op anywhere else — and is still answered strictly.

- **A completed goal drops to the bottom of the checklist.**

  An answered row is a record, not a question. Left where it was, it is a line the
  player re-reads every time they scan the list for what is still to do — and the
  list is longest exactly when they have done the most. So an answered level-up,
  status, event or curse row now sinks under everything still open, and the list
  reads top-down as *what is left*.

  **The enemy rows are the exception**, because a ticked enemy row does not always
  mean a finished one: a body with more Health than one goal completion can take
  (an Alien-Baby board) is answered without being finished — still standing, still
  walking, still on the board beside the list. A body that *did* go down leaves the
  stack and comes back as a ghost row, which sinks with the rest, so "cleared
  enemies at the bottom" falls out of the same rule for free.

  A claimed **event goal** used to be the one answered row that vanished outright —
  claiming it takes it off the run, and the next repaint took its row with it. The
  loop now keeps what the row said (`claimed_event_goals`) so it stays, ticked, at
  the bottom until the game is handed in.

  One real bug fell out of this. `_arm_row` locks a row by asking the loop whether
  it was answered, and **the status rows were the only ones that never told it** —
  so a repaint handed back an open box for a goal already claimed, and ticking it
  again paid it again.

- **The Escape button is always on screen, darkened, with the price under it — and
  five lost runs open it again.**

  The way out was hidden until `can_escape()`, which meant the one player who most
  needed to know a door existed — the one stuck on a game they cannot beat — was
  reading a panel that never mentioned one. It is up whenever a game is in play
  now, greyed until it opens, with a small line under it naming every route still
  to be paid: *"3 more losses, Clear Enemies, or Lose Health"*. All of them at once
  rather than the nearest, because which is cheapest is a fact about the player's
  board that only the player can see; naming one would be advice, naming all three
  is information. A route already open drops off the line; an open door says
  nothing at all.

  And **five lost runs is a door again** (`ESCAPE_AFTER_LOSSES`). The hit gate is
  the honest measure of "this game is costing you", but it is one the player does
  not control: a board of low-damage bodies behind a stack of Temporary Shields can
  take an evening and never land a point of Health. Five losses is not a good way
  out — the board has taken five turns to get there — and it isn't meant to be. It
  is a way out that always eventually arrives.

- **A boss, an enemy, five potion-side items — and the two hooks two of them
  needed.**

  New content off the sheet: **Khidr** (Rogue Legacy, a 2x2 boss whose feat is
  *poke an eye*) and **Doomvas** (*destroy a painting*), plus five items — Cauldron
  (+5 Potions), Old Coin (+6 Gold), White Beast Statue (+1 Potion at the end of a
  game), **Reptile Trinket** (+3 Strength until the end of the next combat whenever
  you drink or throw a potion) and **Ripple Basin** (+1 Temporary Shield for a lost
  run logged before anything has been ticked off).

  Two of them had nowhere to hang. `potion_used` had been declared on `TriggerBus`
  since the potion work and emitted by *nothing*; `PotionSystem.notify_used` is now
  the choke point the signal's own comment always claimed it was, hit once by a
  quaff and once by a throw — "drink or throw" is one event as far as an item is
  concerned, and a bottle that fizzled was still spent. `run_lost` is new: the
  tracker tick (§3), fired once per press of the button, carrying how many goals the
  game has paid out so far. That count is what Ripple Basin's `if_goals=0` reads —
  the first **gate** on a run-scope trigger, and it refuses a hook that carries no
  count at all, because a gate is a narrowing and "can't answer that" is not a free
  pass. The grant lands inside the snapshot `undo_attempt` restores, so an undone
  try takes its shield back with it.

  `data/bosses2.0/hickory.tres` also came back 1x1 rather than 1x2 in the same
  regeneration: the sheet says 1x1 and the sheet is upstream.

- **A borrowed status is its own thing on the checklist, and one chip on the HUD.**

  Every temporary application already had its own row and its own clock in
  `timed_statuses`. What it did *not* have was its own **goal**: `status_objectives`
  summed the whole layer with the permanent stacks and offered one merged row, so a
  run holding a Strength both for good and on loan could only tick, claim and be
  billed for it once. Reptile Trinket is what made that impossible to leave — it
  fires per potion, so three potions are three borrowed Strengths with three
  deadlines.

  So the rows are split. Each timed row carries an `instance` number, and every
  claimable row now has a `key`: the bare status id for the stacks the run **owns**,
  `"<id>#<N>"` for one loan. That key is what the tick box, `answered_this_game`,
  the report's `claims.status_goals` and `claim_player_objective` pass around — and
  the permanent bucket keeping the bare id is what lets a save or a report written
  before any of this still land. A decay on a claimed row sheds from *that* row
  (`remove_status_instance`), where `remove_status` would have spent a borrowed
  stack for a permanent claim. A missed `demand` is billed per row for the same
  reason.

  **The HUD is deliberately the other way round.** `status_list` still merges: one
  icon, one number. What a stack *does* is felt as a total — a permanent 1 under a
  borrowed 3 hits like 4, so it reads like 4. Only the goals split.

- **A pass over the page for text nobody was reading.**

  Four lines and two tooltips are gone, all of them the screen quoting something
  already in front of the player. The board's heading — `Battlefield — 2 closing
  in, 2 swings for 4 damage on every lost run` — sat above a picture of two bodies
  standing on two squares with their reach drawn on them; the board is the summary.
  The report panel's `Now playing: <game>` sat directly under that game's box art,
  and the sentence naming what walked on with it sat above a checklist with a row
  for each of them. `Lost a run` and `Undo` carried a paragraph each explaining a
  verb the player presses a dozen times a run. What is left of the play panel's
  line is the one thing nowhere else on the page: a rematch pays a Dash.

  The header now reads **Roguelike-like** rather than *The Search for the Amulet*.

- **Red means dead. Nothing else on a choice reddens, and a red button asks again.**

  An event's cost line used to warm through pink as the Health left after the press
  ran down, and a second warning — `⚠ You can die here — this leaves you at N
  Health` — fired one press *before* the fatal one. Both fired on most of the
  costly content in the game, which is what made them worthless: the player learns
  to read past a colour and a line that are about to matter. The warning colour and
  the warning words are now spent on one thing only, the press that can end the run
  (`EventSystem.is_deadly`), and a survivable price is drawn exactly like a free one
  however steep it is.

  What replaced the early warning is a **second press**. Clicking a red option
  raises an "Are you sure?" naming the cost and the Health you are holding
  (`EventSystem.confirm_deadly`, on a layer above every modal that can draw a choice
  button). A death here is the whole run, and a run is hours of somebody actually
  playing real games — it is worth one more click. Objects' levers get it too: the
  Blood Donation Machine has never been gated on having Health to spare.

- **Every teleport escapes the game in play, not just the loot ones.**

  A Scroll of Teleportation and a Telepill have walked the run out of a game and
  *then* moved it since §8.2. Ride the Bus did not: `travel_to_game` set the phase
  back to SELECT by hand, so an item that moved you mid-game abandoned it for free —
  no goal-enemy following, no turns for the board, no report. The escape lives in
  `travel_to_game` now, forced past `can_escape()` exactly as loot's is, so the item
  buys the door rather than a pardon. The one exception is the return leg of a
  `play_game` detour, which is not a teleport: that game has already been reported.

- **The piece you are dragging is drawn over the pack it is being dragged into.**

  Godot parents a drag preview to the page and moves it to the front of the page's
  children — and *then* `NOTIFICATION_DRAG_BEGIN` reaches the page, which hangs the
  transient pack (`DragPackPanel`) off that same node, after it. Child order is draw
  order, so a loot cell lifted off the battlefield floor vanished under the panel it
  was being carried to. Fixed on the preview with a `z_index` no later sibling can
  undo, rather than on the panel: the rule is "the thing following the cursor is the
  thing on top", and the panel is not the only thing that can arrive mid-drag.

- **Abyssal Baths runs 2, 3, 4, 5 rather than 3, 4, 5, 6.**

  The whole ladder moved down a rung, not just its first step: Immerse costs 2 and
  Linger's hole is `{3+X}`. Immerse is the gate on the entire event — Linger and
  Exit Baths are both behind it — so a first dip nobody can afford is an event
  nobody sees past the prompt. Sheet-side (`events2.0!Q2` and `!U2`), regenerated.

- **The undo beside the lost-run tracker is gone.**

  It was there because the tracker is hand-driven and a mis-click ought to be
  reversible, and it never earned the space: its snapshots are runtime-only, so a
  reloaded run could not use it at all and the button spent half its life greyed
  out wearing a tooltip explaining why. `GameLoop2.undo_attempt` and its snapshots
  stay — they are what makes a lost run a restore rather than a refund (§3) — they
  simply have no button, and the tracker is a one-way press. How to Play says so.

- **The main menu is titled Roguelike-like, with *The Search for the Amulet of
  Nivlac* as its subtitle.** The name and the pitch were one 36px line.

- **A body that takes its goal and lives is STAGGERED — it stops walking, not just
  swinging.**

  Meeting a goal deals **one** hit, and one hit does not always finish it: an
  Alien-Baby-buffed body has 2 Health, a Dexterity one spends a shield instead.
  Until now the only thing that changed about a survivor was that it held its
  fire. It went on *walking* — a column a turn, closing on the player it had
  already been answered for. You did the thing the board asked and watched the
  board advance anyway, which reads exactly like the goal not having counted.

  It counts. A survivor of its own goal neither strikes nor steps for the rest of
  that game, however the turns arrive — the Amulet's pull (§7.4), a run you lost
  (§3.2) — and whether the goal was ticked mid-game or claimed at the report. Only
  the *game* is bought: the body is still there, still owed, still carrying its
  goal into the next one, which is what its remaining Health means.

  On the board it is the art **darkened** with `STAGGERED` across it and its threat
  colour drained toward grey; its hover and its full card say why. No new art and
  no new symbol — the picture going dim *is* the state.

  `GameLoop2.staggered_this_game` is the record and `is_staggered()` the question.
  It replaced the `hit_this_game` dictionary the turn resolver used to be handed,
  which was the same set assembled by hand at each of its two call sites: the
  movement code needs to read it too now, and three copies of "who has been
  answered for" is three places to get it wrong.

- **Every enemy's portrait rides its checklist row, not just a boss's.**

  The board draws every body as a **picture** and the checklist drew every body as
  a **name**, so pairing a row with the enemy it belongs to meant reading a proper
  noun off one and matching it to art on the other. The lit-pair highlight covered
  the one row the mouse was on; the other four were still a name-matching
  exercise. Both lists carry the art now, in both states, and the boss keeps what
  was actually its own — the orange frame and the "Boss" label on it.

- **The difficulty tier stopped being decoration.**

  `_pick_by_type_tier` fell from "type + tier" straight to "type, **any** tier", and
  the top of the ladder is thinly stocked — nothing at all is authored at Insane,
  and Traditional has one body per rung. So a run that had climbed to High or
  Insane dropped into the type's whole roster and drew Low bodies about as often
  as anything else. A run at Hard that keeps meeting easy enemies is a run whose
  difficulty is a label.

  The widening walks **down the tier ladder within the type** now, one rung at a
  time, never up or sideways — the rule `roll_conjured_enemy` already used, for the
  same reason. A type with a body at the run's tier always spawns one; a type
  without steps down rather than reaching for another genre's goal, because the
  goal is written against the genre and a deckbuilder goal on an action game is
  not a goal at all. An Insane run draws High. Only once a type is exhausted at
  *and below* the tier does the type give way, which nothing on today's roster
  reaches.

- **The Wand of Wishing gets the room it was asking for.**

  Reaching into the whole catalogue was drawn as the same screen as opening a
  chest: a fixed 820×460 panel, a 270px window onto it, and the chest's own
  230×250 cards. Three items visible at a time out of fifty — the rarest item in
  the game presented as a keyhole you scroll a wall past. You cannot compare two
  relics you cannot see at once, and comparing is the entire decision.

  So the wand has its own layout: the panel takes the viewport less a margin, the
  cards shrink to art, name and class with the description moved into the hover
  card (where every other item grid in this build already keeps its long text),
  and a **search** filters on name *and* description — "bomb" finds the relics
  that do something with bombs as well as the ones called one. Rarest first, and
  alphabetical within a rarity, because a wand is spent on the thing you could not
  otherwise have. Around thirty on screen at 720p instead of three.

- **The report checklist follows the board when the board changes under it.**

  A **D10** re-rolls every non-boss body where it stands, a **Scroll of Create
  Monster** conjures one onto the stack, a bomb takes one off — and the report
  step was built once, when the game was taken, and never looked again. So a
  player who spent a charge to escape a goal they could not do went on being asked
  to tick that goal, off a list describing a board that no longer existed.

  It was a deliberate omission grown stale rather than an oversight:
  `Overworld2._refresh` skips that panel on purpose, because it holds tick boxes
  and a repaint that dropped them would be worse than a list one step behind. That
  stopped being true when the rows learned to **resolve themselves** — a confirmed
  row is recorded in `GameLoop2.answered_rows`, not in its checkbox (§2.1), so a
  rebuild re-locks everything answered and can only lose a tick that was never
  confirmed, which the confirm rule means cannot exist. Rebuilding was already
  safe; what was missing was knowing when it was warranted.

  So the panel gets a signature of **what its rows say**
  (`ReportChecklist._play_panel_sig`), and `_refresh` rebuilds when that changes.
  Deliberately *not* the standing list's signature, close as the two are: that one
  counts `in_front`, so a lost run would have rebuilt the panel under the player
  once a turn for a list whose words had not moved. It keys on the enemy's **id**
  rather than its name, since a re-roll onto a different body with the same name
  is still a different goal.

- **The chest-size sum reads as a caption, not a formula.** The values sit **under**
  the faces now, under an **ITEM CHEST SIZE** heading. At 22px a number to the
  right of a face reads as belonging to the next face along; underneath, each is
  unmistakably the caption of the thing above it — and a row of pictures and
  numbers is arithmetic without a subject until something names the quantity it
  totals to. The `+`, the `=` and the answer stay on the faces' own line rather
  than centring against a term that is now two rows tall.

- **The haul screen: rate the game where you just played it, see why the chest is
  the size it is, and leave by a button that names where it goes.**

  Three things about the screen a game ends on.

  **★ Rate moved onto it, beside the cover.** It sat on the play panel's
  checklist, under the Play button — offering the score *while the game was still
  in front of the player*, which is the one moment they have not finished forming
  the opinion it is asking for. It is beside the cover of the finished game now,
  and it saves and stays put rather than opening the tier-list board the select
  screen's own "★ Rate \<game\>" opens: that board over a haul nobody has finished
  taking is a screen in the way of a decision. (It also has to be parented to the
  haul screen rather than the page — the page's tree is under that CanvasLayer,
  so a modal added there opens *behind* the button that asked for it.)

  **The chest says why it is that size.** It arrived as an assertion: a Large one
  under "what the evening earned", with nothing anywhere saying why it was Large
  rather than Small — so the one reward that scales with how hard you fought was
  also the one that could not be read as a consequence of your fighting. The rule
  (§8.2) is simple enough to show, so now it is shown, as a sum: 🏆 +1, then a face
  per body with its own difficulty as its value, `+` between them, `=` the chest.
  One small wrapping row above the chest.

  The terms are a new `GameLoop2.chest_point_breakdown()`, banked at each kill
  beside the points themselves and read *before* `claim_chests` empties the pool.
  **Recorded, not reconstructed** — a body a mine killed during a lost run is
  defeated inside `attempt_turn`, so it never lands in the report's own defeat
  list while its points do land in the pool, and a screen deriving the sum from
  that list would under-count exactly the bodies the player is proudest of. The
  new list rides the undo snapshot and the save with the points it explains, so a
  taken-back kill takes its face back too.

  **The way out names its destination.** "See what's here" describes a feeling
  rather than a place; it is **"Go to Event"**, **"Go to Shop"** at a hub owing no
  event, and "Travel on" otherwise, with the event winning when both are owed
  because the event is what actually opens next.

  Which meant **the shop had to come off the screen**. It was mounted into the
  left column and handed back to the page on the way out — four sections fighting
  for a 720p canvas, and a button reading "Go to Shop" beside a shelf the player
  is already looking at names nothing. The shelf stays under the board per §14 and
  the page's own chain mounts it after the event, exactly as it does when no haul
  screen was involved; the screen keeps only the hub's id. `release_shop` and
  `_adopt_shop` go with it.

  One test went too, and deserves naming: `test_the_shelfs_item_card_opens_above_
  the_haul_screen` set its hub up *after* `_report_beat`, which already builds the
  screen in the same breath (§7.4) — so `screen._shop` was null and its own guard
  returned early without asserting anything. It had not been testing its subject
  for some time.

- **An unread scroll has a name of its own, and it is a different one every run.**

  A scroll's mask used to be the string `"Unidentified Scroll"` — the same string
  for all eight of them. A potion masks as a bottle colour and a pill as a capsule;
  a scroll is a sheet of paper, so **the writing on it is the only thing there is to
  vary**, and nothing was varying. Nine pack slots of one repeated label is not an
  inventory, it is a row of identical unknowns.

  It also made **Scroll of Identify answer its own question.** `LootSystem.pick_label`
  handed the picker `ScrollData.display_name` — the *real* name — because with
  nothing else to tell two rows apart a masked list was not a choice either. So the
  screen whose entire job is "which of these do you want to learn" opened with
  "Scroll of Fire, Scroll of Amnesia, Scroll of Remove Curse" already written on it,
  and choosing was a formality.

  Both halves are one fix. Every run now **deals each scroll a meaningless title** —
  `ZELGO MER`, `ah bloto festr` — which it wears until read and which means something
  else entirely next run. A coin per scroll: half wear one of **35 authored whole
  names**, half wear **2-5 syllables** off a **39-part list**, joined with spaces. The
  two kinds look alike in a slot and are meant to; the player cannot tell an authored
  label from an assembled one, so neither leaks anything about what is underneath.
  **Every title in a run is distinct**, for the reason no two potions share a colour
  word — two scrolls both answering to `TEMOV` make the run log ambiguous about the
  very mystery the player is tracking. (The sheet credits `TEMOV` to both NetHack and
  WazHack; the generator drops the duplicate, 36 rows becoming 35 labels.)

  The picker now shows the mask **for every kind**, `pick_label` collapsing to
  `display_name`, because all three alphabets finally have one worth showing.
  Identifying reports both halves — *"ZELGO MER is Scroll of Fire!"* — since the fact
  worth having is the one that also teaches you to read the other ZELGO MER in your
  pack. Amnesia puts back **the same** title: the page never changed, you stopped
  knowing.

  Content, so it lives in `data/`. The bag is two right-hand columns of the
  `scrolls2.0` sheet, generated into `data/scroll_names.tres` (a new `ScrollNames`
  resource) by `generate_scroll2_tres.py` and loaded by path the way `AtlasView`
  loads `atlas_layout.tres`. `PillSystem.COLORS` and `PotionSystem.COLORS` stay
  `const` arrays because those are matched to a *folder of art*; these are authored
  words with a source game credited against each, like every other row in the
  project. The deal is `GameState.scroll_name_map`, persisted — a reloaded run that
  redealt would wipe out everything the player had worked out.

- **A teleport read mid-game escapes the game instead of fizzling on it.**

  `Overworld2.loot_teleport` returned `""` while a game was in play, on the grounds
  that moving the run halfway through a game is not a thing the loop can mean. It is:
  it is called **escaping**, the loop has had a word for it since it shipped, and
  walking out of a game that will not go down is the most useful moment a teleport
  will ever have.

  So it calls `escape_game(true)` and then moves you. The `force` flag skips
  `can_escape()` — which ordinarily wants the game to have drawn blood first — and
  **skips nothing else**: the goal-enemy still walks on and follows you, the board
  still takes the turns finishing a game owes (§7.4), and the game is still not
  credited. The gate asks whether the game has hurt you enough to deserve a way out;
  spending a piece of loot on the door is a different answer to the same question.
  You are buying the exit, not a pardon.

  Both consumables that teleport come through the one function, so the **Telepill**
  escapes too — one rule for moving the run off a game. Two dead ends say so in full
  rather than reading as "nothing happened": an escape that kills you ends there, and
  a graph with nowhere to put you still charged you for the game you walked out of.

- **The Battleworn Dummy's Setting 1 pays a potion.** Slay the Spire 2's dummy
  procures a potion, which is what the row's own comment has said its label means
  since it was authored; it paid `gain_scroll 1` only because scrolls were the whole
  pack at the time. The shared reward-token parser in `generate_status_tres.py` knew
  `gain_scroll` and the category `gain_loot` but not the other two named kinds, so
  `gain_pill` and `gain_potion` were taught to it in the same commit — `EffectSystem`
  has registered all three since potions landed, and a sheet cell asking for a potion
  would otherwise have raised "unknown reward verb" for a payout the runtime could
  already make.

- **Four more games owned** — For The Warp, Gatekeeper, Node Farm and West of Dead —
  regenerated from the workbook, which also moves the owned/downloaded atlas layouts.

- **Pick loot up by picking it up — the pack shows for as long as you hold it.**

  Taking a piece off the battlefield floor was five steps: click the square, wait
  for a `LootDropModal` to open over the board, find the pack inside it, drag the
  piece into a slot, close the modal. **Four of those five exist to get the pack
  onto the screen**, and the pack is nine cells that can simply BE on the screen
  for as long as the player is carrying something.

  So the token is a **drag handle** (`FloorLoot`) and the pack is **transient**
  (`DragPackPanel`). Drag a piece off its square and the 3×3 appears **to the left
  of the board** — the piece is on the board and the pack is where it is going, so
  the drag runs right-to-left and the panel sits at the end of that run rather
  than over the square it started on. Drop it in a slot, drop it on the bin, or
  drop it on nothing; the carry and the panel end together. Nothing on the page
  moves to make room for it.

  It hangs off `NOTIFICATION_DRAG_BEGIN`, which reaches every Control the moment a
  drag starts anywhere in the viewport — the one signal that means "the player's
  hand is full" — and only when the payload carries a `floor` square, since a drag
  inside the loot window already has a pack in front of it. The payload is the
  pack's own `loot_take` plus that square, so `LootGrid` keys off the presence of
  `floor` rather than a second payload kind and every rule about taking loot stays
  in the one place that already holds them. `LootTrash` now arms itself on arrival
  as well as on the notification: a bin built BY a drag never sees the drag begin.

  **A full pack is a trade, not a wall.** A floor take is the only take with
  somewhere to put what it evicts, so it is the only one allowed to land on an
  occupied slot: the two swap, and the carried piece goes back onto the square the
  new one came off (`GameState.swap_loot_entry_at`). The count never moves, the
  square is never left empty, and a mistake costs a drag rather than a piece —
  which is also the grammar the grid already spoke, since dropping onto a piece
  has meant "swap these two" since the pack was allowed to have holes in it.

  **The bin asks first**, on the same terms a carried piece binned in the loot
  window does. Binning a floor piece is strictly worse than doing nothing — one
  left lying is swept onto the haul screen and is still yours — so the one gesture
  on the board that destroys something and gives nothing back is the one that gets
  a question.

  **A click now does nothing, deliberately.** A second way to take a piece would
  be a second set of rules about a full pack, and the drag is the one with the
  good answer. Reading a piece is still free: the hover card costs no gesture.

- **A body drops loot on the board; the game you beat pays the relics.**

  The floor and the reward screen swapped halves (`docs/games-first-redesign.md`
  §8.2). A defeated enemy used to leave a relic CHEST on the square it fell in,
  and a chest is a question the board is not allowed to answer — its card
  deliberately said nothing about what was inside, so what stood on the square was
  a gold ✦ standing in for an offer you could only read by opening it. Three
  bodies was three of those, three Small chests, three separate questions each
  worth less than the last.

  **The floor pays LOOT now**: one piece per body — a scroll, a pill or a potion,
  on the same three-way split as a game's own payout, a boss included — laid on
  the square it died in and **drawn as itself**. That is the point of the swap: a
  piece of loot IS a thing, so the board can show it. The token wears the same art
  the pack and the loot window draw (`LootSystem.art_texture`, sized through
  `art_box`, so the **horse dose still comes back bigger** on a battlefield), an
  unidentified piece still shows only its anonymous vial or capsule, and pointing
  at one gives the same hover card every other surface gives — plus the two things
  only a piece lying on a board knows: which square, and what leaving it costs.
  Clicking it opens the ordinary `LootDropModal`, which is what makes the
  nine-piece cap answerable **from the floor** rather than a reason to leave a
  piece where it lies. It is swept onto the haul screen at the report **win or
  lose**, as ONE table rather than one question per square: the kill is what
  earned it, and that already happened.

  **The relics are what beating the game buys.** A win is worth one chest point on
  its own — a Small chest with nothing standing on the board — and every non-boss
  body defeated since the last report adds its own difficulty on top: **Low 1,
  Medium 2, High 3, Insane 4**. The total is spent on the ladder every scaling
  payout in the game already walks (`Data.chest_reward_sizes`): the chest grows
  Small → Medium → Large → Huge, and past a Huge it **splits into a second chest**
  rather than running off the end. Three High kills on a game you beat is ten
  points — two Huge chests and a Medium — arriving together on the post-combat
  screen, where you can weigh what one chest is offering against the others.

  The tier is the enemy's **own authored difficulty**, not the tier the run has
  climbed to. That column is a *gate* — a Low enemy still turns up in an Insane run
  — and paying for the run's progress rather than for the thing you actually
  fought would make the reward stop describing the fight.

  **Miss the goal and you get nothing from the pool.** `GameLoop2.claim_chests`
  is where that gate lives: the points are banked at the kill (`_defeat`, under the
  same `drop` branch the gold rides, so a **bombed** body still buys nothing) and
  spent at the report, and a report that wasn't a win empties the pool without
  paying it. A **boss** is the exception it always was — it banks a chest of its
  own (1 point, plus There's Options), rolled from the boss pool, kept beside the
  kill chest rather than folded into its points, and paid whether or not the game
  went your way. Two bosses are two chests, never one bigger one.

  The banked pool rides the save and the undo snapshot, so a run reloaded mid-game
  still owes what it owed and taking back a lost turn can't mint points out of a
  fight that no longer happened. A save written while the floor still held relic
  chests reads back as a bare floor — no square on the new board means the same
  thing.

- **You can throw one now, at a square you pick.**

  Step 5 of `docs/potions-design.md` §11 — the half of the kind that is not a
  pill with better art. A potion's card offers two buttons: **Quaff**, which
  happens on that screen, and **Throw**, which arms a picker on the board, takes
  the card off screen, and resolves where you click. The bottle is not spent while
  you are aiming, so backing out costs nothing and there is no confirmation after
  the click — arming the picker and clicking a square are already two deliberate
  acts, and a dialog between them would sit in front of the fastest board verb in
  the game.

  **It aims at GROUND, never at a body.** That is Red Candle's rule (§17.3) and it
  is right here for the same reason: a Fire Potion thrown at empty ground two
  columns in front of the stack is one of the best things you can do with one, and
  a picker that only lit up bodies would make it impossible. `BattlefieldView.aim_cells`
  was widened rather than forked — it takes an `ItemData` or a `{target_kind,
  col_min, col_max}` aim request now, because one highlight rule and one
  accepted-click rule is the whole reason that function exists.

  **The area words are the board's**, as `GameLoop2.area_cells(cell, area)`:
  `cell`, `row`, `col`, `3x3`, `5x5`, `cross`, `board`. Clipped, never wrapped — a
  3x3 centred on the corner of a 4x4 board is four squares, and that is a real cost
  of aiming at the edge rather than something refunded on the far side. **The area
  resolves twice and the two lists differ**: cells for the tile clause, deduped
  instances for anything aimed at a body, so a 2x2 standing under a 3x3 throw takes
  the clause ONCE. That follows the bomb rather than the tile, and the difference
  between them is the difference between a thing that happens once and ground that
  keeps happening — the fire the bottle leaves behind still bills all four of that
  2x2's cells, every turn, for three games.

  **A throw is not a bomb.** An Explosive Ampoule goes through `_damage_enemy` per
  body and not through `_explode`, so it fires no `bomb_used` (Blood Bombs is not
  paid by a bottle), is not widened by Brimstone or stunned-in by Sticky, and costs
  no Bomb charge — the potion's own `area=` is its whole geometry. What it inherits
  is the fairness half: a body it kills is destroyed rather than defeated, and a
  boss takes no damage from one, because a Rare bottle that one-shot a boss's
  Health would make §7.1 a suggestion.

  **A body knows what it started with.** Board entries carry `max_health` now,
  seeded when they spawn and serialized beside `health` and `shield` — thrown
  healing stops at it, Fruit Juice raises it and the current pool together (a
  1-Health goblin becomes a 3-Health goblin: three bombs, not one), and the board
  draws `❤2/3` on a body that is not sitting at its ceiling. It was the number the
  enemy health bar had been drawing a fraction against without ever being told.

  **Sacred Bark widens the shape by one rung rather than by a multiplier**, because
  a grid has no way to be exactly twice as big: `3x3` → `5x5`, a row or column →
  the cross, and `cell` stays `cell` — a radius of zero doubles to zero, and a Bark
  that turned every single-target throw into a nine-cell blast would make the aiming
  pointless. A line becoming the cross is the widening this game already has a word
  for, since that is exactly what Brimstone does to a bomb.

  **The Landmine gained a second trigger, and it is a spec edit.** `units2.0` now
  authors `enemy_enters: detonate; damaged: detonate`, and §17.1's "the pair is the
  whole vocabulary" line is a trio. A mine caught in a thrown Ampoule's row goes up
  — and so does one caught in a bomb blast, which it never did before, because a
  thing with `Health 1` that nothing can damage is carrying a number for
  decoration. The blast that answers is the MINE's, so it carries Brimstone, Sticky,
  Hot Bombs and `bomb_used`; the potion's own damage stays un-upgraded. It is a
  trigger word rather than a rule hardcoded to "0 Health runs your detonate"
  because the next unit will want to react to damage differently — a barrel that
  simply breaks, a totem that fires something off when shot.

  **One correction the build made to the plan.** §4.7 said to take the unit off the
  board before its `damaged:` list runs, reasoning from Hot Bombs laying fire back
  over the same cell. Wrong: `detonate` goes back through `detonate_unit`, which is
  what spends the unit, guards the chain and carries the bomb modifiers — and which
  refuses a cell with nothing on it. A mine erased ahead of its own trigger quietly
  failed to go off, and the test that caught it was Blood Bombs not being paid. The
  list runs with the unit standing there; the cell is cleared afterwards.

  Every dead end is a fizzle and the bottle is identified either way: a throw at
  empty ground says so, Raise Level's `N/A` throw smashes and does nothing, and
  Potion of Uselessness does nothing loudly in both directions. The **Throw button
  is offered on every unknown bottle** including that one — hiding it for unknowns
  would leak which bottles have no throw, which is precisely the fact the gamble is
  selling.

- **You can drink a potion. You still cannot throw one.**

  Step 4 of `docs/potions-design.md` §11 — `PotionSystem`, autoload #23, and the
  first of the two verbs. A potion is now a piece of loot in every way the pack
  knows about: it drops, it draws, it drags, it bins, it echoes, and drinking it
  resolves. What it does not do is land on a square, which is step 5.

  **The run deals 15 of 37 vials and leaves 22 meaning nothing.** That spare pile
  is most of the bag, and it is what makes the fifteenth potion undeducible: knowing
  fourteen colours tells you nothing, because the last one may well be one of the
  twenty-two that never drop. **The deal is by colour NAME rather than by file**,
  which the design did not foresee — Golden and Magenta each ship twice (NetHack
  and Shattered Pixel Dungeon), and since an unknown bottle introduces itself by
  its colour (decision #18), two potions both answering *"Golden Potion"* would
  make the run log ambiguous about the exact mystery the player is being asked to
  track. Both files stay in the pool; at most one of each pair is ever dealt.

  **An unknown bottle says its colour out loud**, which is the one place potions
  deliberately depart from pills: a pill's capsule is never spelled out, because
  writing "green is Bad Trip" hands back the deduction the spare capsules exist to
  prevent. Naming a colour is not naming what is in it, 37 vials cannot be told
  apart in a run log any other way, and *"you drink the swirly potion"* is the
  genre's own voice. The vial's game is credited beside it until the bottle is
  known, and then the potion's own reference takes over.

  **Identification covers both verbs at once.** Drink an unknown swirly bottle,
  learn it was Fire Potion, and the card shows what throwing a swirly one does from
  then on. The alternative is thirty facts instead of fifteen, and a quaff-or-throw
  choice that turns into a research task — you would throw bottles you had already
  drunk purely to fill in the other half of the page.

  **A quaffed buff is borrowed, and the layer to borrow it was already there.**
  Speed Potion's +5 Dexterity passes `games` straight through to the timed-status
  layer built three entries ago, and dies at the next `beat_game` with a permanent
  Dexterity underneath it untouched. That layer shipped before anything could apply
  one precisely so this commit could not turn out to be a clock bug. Fire Potion's
  Burn carries no clock, because Burn is a debt.

  **`gain_level` needed the level-up path to come out of the overworld.** Potion of
  Raise Level pays the character's ordinary level — the same stats, the same reward
  — with the condition simply not consulted, so `GameState.grant_level_up` is now
  where one level lives and `Overworld2` keeps only the two things that are about
  EARNING one: the condition, and the bonus-level chain. A run with no character
  cannot level, so the potion reads the counter rather than trusting the call and
  fizzles in words when nothing moved.

  Everything kind-blind widened by adding `"potion"` in one place, exactly as the
  scroll-deltas commit set up: Amnesia forgets a potion, Identify offers one, the
  pack draws one with a 🧪 on it. `DevTools` grants one (with the vial in the
  detail column, and without identifying it — a debug grant that gave the answer
  away could not be used to test the finding out), and `EffectSystem.gain_potion`
  exists for whoever authors the first potion relic. **The per-game payout is still
  the old scroll/pill coin**: the three-way split is step 7, and a test pins that,
  so the run does not start paying out a kind that is half built.

  33 tests in `test_potion_system.gd`, including the colour-list check run in BOTH
  directions — art that ships without being listed is art no run can ever show,
  which is the one gap `test_pill_system.gd` has.

- **Fifteen potions exist as content, and none of them can be spent yet.**

  Step 3 of `docs/potions-design.md` §11 — the data layer, deliberately ahead of
  anything that runs it. `PotionSystem` and the two verbs are steps 4 and 5; this
  is the same discipline the timed-status layer shipped under, so a content bug
  and a resolver bug can never turn out to be the same bug.

  **A potion is the first piece of loot with two VERBS.** A scroll hides its name
  behind one shared art and a pill hides its name behind a colour, and each is one
  effect behind a mask. Every `potions2.0` row authors two: an `On Player` side and
  an `On Tile` side, and the player chooses which they are buying at the moment
  they spend it — **quaff** it, or **throw** it at a square of the board. So
  `PotionData` carries `quaff` and `throw` rather than one `effect`, with
  `ops(verb)` / `line(verb)` where the pill has `ops(horse)` / `line(horse)`. The
  Preference describes the QUAFF and the throw is usually its mirror: Fire Potion
  is Negative because drinking it costs 3 Health and sets you alight, and thrown it
  is the strongest offensive piece of loot in the game. That is what keeps an
  unidentified bottle a two-sided gamble rather than a one-sided one.

  **The 30 effect cells are written** (`tools/_potions2_effect_cells.py`). Both
  machine columns had been empty since the sheet was drafted, and decision #30
  reserved them for a build session rather than for the design; they are §7.3's
  first pass, verbatim. The loudest row is Fire Potion, whose throw puts all three
  of its clauses over the same 3×3 — nine squares of burning ground, 1 damage and
  +3 Burn on everything standing in them, off a **Common** bottle, and 3 damage and
  3 Burn on you if you drink it not knowing what it is. `games=1` appears only on
  the rows whose prose says *"until the end of the next combat"*: Fire Potion's Burn
  carries no clock, because Burn is a debt and a debt that expires by itself is a
  suggestion.

  **The two columns parse in two dialects**, and the generator refuses a quaff verb
  in a throw cell or the reverse. They diverge more than they look — a quaffed
  status lands on the drinker (`target: "player"`) and a thrown one on every body
  an `area=` covers, and neither side carries the other's word. That check is what
  turned up the one thing the plan had wrong: Raise Level's `On Tile` **prose** cell
  is the sheet's `N/A` as well as its effect cell, so one potion in fifteen has no
  throw line at all, and whatever draws the card in step 4 has to read that blank
  as *"this one cannot be thrown"* rather than as missing text. Uselessness is the
  contrast — no throw ops, but prose that says *"Do nothing"*, because doing nothing
  loudly is not the same as having no tile side.

  `Data.roll_potion` is `roll_scroll`'s twin, rarity-weighted through
  `roll_item_rarity` so **Luck rides a potion drop for free**. The roster is
  9 Common / 3 Uncommon / 3 Rare, which sits on the shared 75/20/5 ladder with no
  potion-specific weighting. It gets **no `find_weight`**, unlike a scroll:
  `potions2.0` has no Notes column to author one in, and a field nothing can write
  is the exact mistake `rarity` was making until the entry below caught it.

  15 tests in `test_redesign2.gd`, including the sweep that every status and tile
  the 30 cells name is content that actually exists — the generator parses words,
  it does not look them up.

- **Every scroll in the game was Common, and one verb at a time learned to mean
  loot.**

  Step 2 of `docs/potions-design.md` §11 — the scroll deltas potions would
  otherwise inherit in their broken state, done before the potions rather than
  alongside them.

  **The roller was reading a field nobody wrote.** `ScrollData.rarity` has existed
  since the scrolls were re-authored, `Data.roll_scroll` has weighted by
  `rarity_index()` for just as long, and `generate_scroll2_tres.py` never carried
  the sheet's Rarity column onto the resource — so all seven scrolls landed on disk
  as Common and the weighting had nothing to weight. It reads it now, and the
  roster is 3 Common / 4 Uncommon / 1 Rare. The generator also carries the sheet's
  **Description**, and an authored sentence beats the one the UI assembles from the
  ops: Amnesia's op can only name one kind, and only its sentence knows that
  *"Identified Loot"* is the category the player recognises. The pack's hover and
  the collection's cell had a copy of that assembly each, one wording adrift; both
  go through `ScrollSystem.scroll_text` now, which prefers the authored line and
  assembles only as a fallback.

  **Scroll of Remove Curse ships with an effect.** It was added to the sheet as a
  row with a Description and a blank Effect, which is why no `.tres` for it had
  ever been generated. Its target is the one thing on the checklist that never
  clears itself: `curse_goals` had `add`, `has`, `trigger` and `tick` and no way
  off the list early, and `trigger` is the opposite of removal — meeting a curse's
  condition pays its bill and leaves it standing. `GameState.remove_curse_goal`
  takes a row off, the op offers a picker listing each curse by its condition and
  how long it has left, and Curse of the Bell — Timer `N/A`, `games_left` of −1 —
  is the row a Rare scroll exists to answer. (These are curse **goals**, the live
  checklist rows, not the shelved curse **cards**; `remove_active_curse` is a
  different list with the same word.)

  **Amnesia forgets loot and Identify learns it.** Two verbs that had grown past
  their implementations in the same direction: Amnesia's cell said
  `forget scroll 1` under a Description promising Identified Loot, and Identify
  offered carried scrolls under one promising Loot — dead weight two thirds of the
  time, in a nine-slot pack that will soon hold three alphabets. Both are
  kind-blind now, through `LootSystem`, which is the layer that knows there is more
  than one alphabet: `identified_types` / `unidentify` / `forget_identified` /
  `carried_unidentified` are the shared half, and the pills' horse Amnesia — which
  has authored `forget loot all` since it shipped and carried its own
  implementation of it — drops onto the same call. One correction fell out of the
  merge: a `loot` forget used to run its count against *each* alphabet in turn, so
  "forget 1" forgot one scroll **and** one pill. It forgets one thing now, drawn
  from everything known. Identify's candidates are entries rather than scroll ids,
  deduped per **type** — two capsules of the same unknown colour are one fact to
  learn — and the picker names a scroll while leaving a pill as its capsule, since
  a pill's mask *is* its colour and the run protects that everywhere else.
  `identify_scrolls` still parses, to the wide op.

  **A find rate that cannot break the rarity ladder.** Identify's sheet note says
  *"Has a +25% find rate"*, which nothing implemented. It is a `find_weight` float
  read out of that prose, applied as a weight **inside** the bucket the 75/20/5
  roll already chose — so Identify is 1.25 draws to every other Common's 1 and can
  never turn up in place of a Rare. A flat "25% of scroll drops are Identify" would
  have made rarity mean something different for one scroll.

  `test_scroll_system2.gd` grew 17 tests over the four verbs and
  `test_redesign2.gd` four over the generator's output, including the one that
  pins the find rate to the prose it is parsed from.

- **Statuses can be borrowed: the first thing in this build with a clock on it.**

  Every status until now was a thing you had until you worked it off. Potions
  (`docs/potions-design.md`) need one that is yours for a game and then is not —
  nine of the fifteen say *"until the end of the next combat"* — and nothing in
  the build could express that: statuses are permanent until completed (§13), and
  only the ground counts games (§17).

  So a status now has **two layers**. `player_statuses` (and a board entry's
  `statuses`) hold what you own; a **timed layer** beside each holds what you
  borrowed, as rows of `{id, stacks, games, shield}`. Every read — `status_stacks`,
  `status_list`, `combat_totals`, `enemy_statuses`, `enemy_combat` — asks for the
  sum, so nothing downstream had to learn the layer exists. A layer rather than a
  clock on the stack count, because a status can be **half owned and half
  borrowed**: a run carrying a Dexterity from an item and then drinking a Speed
  Potion has 2 that stay and 5 that go, and one integer cannot say that. A row
  expires **whole**, and two potions drunk before one game are two clocks.

  **They run out where the ground burns down** — `GameLoop2.beat_game`, one pass
  for the player and every body on the board, reported in its result dict beside
  `tiles_expired`. Beaten or missed, walked away from or fought to a standstill:
  what the potion bought you was this game, and this game is over now.

  **A borrowed clause says so, everywhere the goal is quoted.** `goal_text_for`
  appends *", this game only"*, the checklist rows carry it, and every status pip
  on every surface grows a `⏱ This game only.` line out of one new
  `StatusData.clock_note` / `clock_suffix` pair. A clause the player cannot tell is
  temporary is one they will route around a tax that is about to lift.

  **And a borrowed Dexterity takes its shields back.** This is the one place the
  new layer knowingly departs from §13.4, which says shields are a pool the status
  hands out and never a reading of the stack count. Under that rule alone a thrown
  Speed Potion (+5 Dexterity) would hand a body five permanent hits' worth of
  armour off a Common bottle. Each timed row now remembers what its application
  granted, and on expiry the body's pool drops by `min(granted, pool)` — shields
  already spent are not billed twice, and a pool something else refilled is not
  raided to pay a debt the row no longer has. **Permanent Dexterity is untouched**:
  the claw-back belongs to the clock, not to the status.

  A decay spends the **borrowed** stack first, since it is leaving anyway. The
  ceiling (Burn's "Max: 3") applies to what the layer adds and never to the
  permanent count under it — that cap is a rule about the way *up*, and a read that
  clamped it would freeze the very stacks `apply_status` is careful to let tick
  down. Both layers ride the save, on the player and on every body; a save from
  before this restores as a run carrying nothing borrowed.

  Nothing applies one yet. `test/test_timed_statuses.gd` is what lets the layer
  land before the content that will.

- **A tick is a confirm, and a confirm resolves NOW.**

  The report was the only moment anything on the checklist could happen. That was
  fine while a game was one long wait for a single point; it is wrong now that the
  board moves whenever you *fail* and a kill is something you can go and make — a
  goal cleared in the first hour sat unpaid for the rest of the evening, and its
  reward was behind a screen you had not reached.

  Every box on the checklist now asks once ("did you really?") and, on Yes,
  **resolves on the spot, mid-game**: the enemy takes its hit and drops its chest
  on the square it fell in, the bonus pays, the `demand` is answered, the level is
  taken, the event goal is claimed. Every row type, and losing runs gates none of
  it. **There are no take-backs** — the confirm is the safeguard, and past it the
  row locks, ticked and done. (Undo, beside the lost-run tracker, still takes back
  a *turn*; that one is the board's, not yours.)

  **The loop remembers, not the boxes.** The page rebuilds the checklist on every
  repaint, so `GameLoop2` keeps the per-game record instead: `cleared_this_game`
  and `instead_this_game` (a survivor of a mid-game clear still holds its fire for
  every turn of the report), `goals_met_this_game` (a player clause riding a goal
  still ticks for it), `answered_this_game` (a `demand` answered at noon is not
  billed at midnight), and `answered_rows` for the bonus / curse / level-up rows
  the others have no room for. All of it clears when the game is chosen or handed
  in, rides the undo snapshot, and is saved.

  **A body you killed still pays its bonus.** The report always resolved bonuses
  *before* goals so "an enemy you failed can still pay its bonus" held; with the
  goal resolving when it is ticked, the order is the player's. `_ghosts` keeps the
  entry a body defeated this game used to be, its row stays on the list, and
  `claim_enemy_bonus` reads it — otherwise ticking in the "wrong" order silently
  forfeited a reward that had been earned.

  The report is left with what is still outstanding, which in practice is nothing:
  `ticked_fulfilments` and `ticked_status_claims` skip any row that is pressed
  *and* locked, so nothing is ever hit or paid twice.

- **Chests land on the board, on the square the body fell in.**

  A defeated enemy's chest used to exist only as an entry in the page's drop
  queue, which meant the reward for clearing a goal was always *behind the report*
  — you could not have it until you had handed the game in. Now the loop owns a
  **floor** (`GameLoop2.drops`, cell → `{items, boss}`) and the chest is laid on
  the square the body died in: its leading cell, the one nearest you, so a long
  enemy leaves its loot at the end you were looking at.

  The board draws a pressable `✦` token there (`BattlefieldView._drop_node`,
  ringed thicker for a boss's) and reports the press through `drop_clicked` →
  `Overworld2.collect_floor_drop`, which opens the same `ItemDropModal` the haul
  screen would have used. The floor is a place a chest can be answered *earlier*,
  not a second kind of reward. Its hover card says how big the question is and
  that leaving it is allowed, and deliberately **does not list what is inside** —
  reading the answer off a tooltip would make opening it a formality.

  **A chest never blocks anybody.** `fits_at` does not consult the floor, so a
  body walks onto the square and the chest is shoved aside instead
  (`_displace_drop`, from `_move_entry`): nearest free square by squares walked,
  ties broken **away from the player**, off field when the board is full. Loot
  drifts back toward the wilds rather than into your lap, so crossing the board
  for a chest is worth something. A body cleared while it was still waiting in the
  off-grid queue has no square to fall in and its chest goes straight to the haul.

  **Reporting the game sweeps the floor** (`sweep_drops`, called from `report` the
  moment `beat_game` returns), so nothing is ever lost by walking past one — what
  you did not stop for is on the reward screen with everything else, including
  whatever the bodies that very report cleared just dropped. The floor saves and
  restores with the rest of the loop, and an item id the catalog no longer serves
  is dropped on the way in along with any chest it empties.

- **Extra turns: reporting a game no longer moves the board.**

  The amulet ladder was 1 / 2 / 3 turns per reported game, so every game handed
  in moved the stack whether or not the player had struggled at it. It is 0 / 1 /
  2 now, and the floor is the point: out in the wilds you can play a game, report
  it and walk away with the board exactly where you left it. The stack moves for
  two reasons and both are things that happened — **you failed** (a lost run, one
  turn each) or **you are close to the win** (this ladder).

  The readout says what it is: `⏱ EXTRA TURNS 0` / `1` / `2`, in the band's
  colour, with the hop count that caused it. Cards quote the same price
  ("Enemies speed up — 1 extra turn", "Still no extra turns"), the resolve's
  counter reads `EXTRA TURN 1 / 2`, and `RunDifficulty` is authored in those terms
  throughout (`EXTRA_FAR/MID/NEAR`, `extra_turns_for_hops`, `band_name`,
  `extra_text`, `ladder_text`).

  **The threat readouts had to move with it.** "2 swings landing for 2 damage next
  game" now reads zero for a game you are about to report, which is true and
  useless — so they are priced in LOST RUNS instead: "2 closing in, 2 swings for 4
  damage on every lost run", per-body `⚔3` for the swing one turn would throw, and
  `in 2` for the lost runs of walking it still owes. `attacks_next_game` →
  `attacks_in_turns` (defaulting to one turn), `games_until_strike` →
  `lost_runs_until_strike`, `stacked_damage_per_game` → `damage_per_lost_run`.

  Found while fixing the suite: the tests' `_tick()` helper was `beat_game`, which
  is how nearly every board test walked a body forward — and with a zero floor
  that walks nowhere. It is `attempt_turn()` now (`_turn()`), with `_report()`
  where a test is really about the end of a game. Two unbounded `while col > 1`
  march loops in other files would have hung the suite outright rather than
  failing; they are bounded and turn-driven now. And two test scripts were left
  calling the old `RunDifficulty` API — GUT **silently skips a script that will
  not parse**, so the suite came back green with 350 fewer tests in it. Both are
  fixed; it is worth remembering that a passing run with a smaller `Tests` count
  is a failing run.

---

- **Escape opens on the hit.**

  A game you cannot beat has always had a way out; the question was what earns
  it. It used to be five lost runs — a counter standing in for "this game is
  hurting you", because back then nothing else measured that. The board measures
  it directly now, so the gate is the thing itself: **Escape is offered the moment
  an enemy's attack takes Health off you during the game in play.**

  It falls straight out of the two changes above. Lose runs, the enemies take
  turns; a Temporary Shield stops the first swings outright; the door opens on the
  swing that gets past them. So the way out arrives exactly when the game starts
  costing the one thing you cannot make more of — and never merely because you
  were patient. `ESCAPE_AFTER_ATTEMPTS` is gone.

  A **swing only**: Burn's bill and an event's price cost real Health and do not
  open it, since neither is the game in front of you refusing to go down. It is a
  fact about the game in play — `GameLoop2.hurt_this_game`, cleared when a game is
  chosen and when one is reported, saved with the run, and rewound by an attempt's
  undo, so taking back the tick whose turn drew blood shuts the door again. The
  second door is untouched: a game this run has already beaten is escapable from
  the first second, because there is nothing left to prove at that one.

  The price is unchanged — the goal-enemy still follows you, the stack still takes
  its turns, and no beat is banked. Only the gate moved.

---

- **The two shield pools are named for the one thing that separates them.**

  What a game grants are **Temporary Shields** — they expire when it is reported.
  What is gained off the board (a pill, Barricade banking a resolved game) are
  plain **Shields** — they stay until something breaks one. That is the whole
  distinction, so it is the whole of the name; "Bonus Shields" said where they
  came from, which is the part nobody has to plan around.

  The FIELDS keep their older names, `shields` and `bonus_shields`: those are the
  keys every save is written with and the stat names authored content grants
  (`gain_stat shields 1` is Anchor, `gain_stat bonus_shields 2` is Balls of
  Steel), and swapping them would flip the meaning of a word inside every existing
  save and every `.tres` that says it — with the two names trading places, a
  single missed site would silently fill the wrong pool. So the mapping is stated
  once, at the fields, and the words the player reads come from
  `GameState.TEMP_SHIELD_NAME` / `SHIELD_NAME` through two helpers that agree
  their own plurals. Nothing types either name inline any more.

  Content text came from the sheet, not from a hand-edit: **Anchor** now reads
  "Gain +1 Temporary Shield" and **Barricade** "unspent Temporary Shields become
  Shields", edited in `tools/Roguelikes.xlsx` and regenerated. The pills needed no
  change — "Gain +2 Shields" was already exactly right for the pool they fill.

---

- **Shields stop hits, not attempts — and one shield stops a whole hit.**

  Two mechanics were wearing one resource. Shields were the TRIES at a game (a
  lost run spent one) *and* the armour you met the stack with, so every failed
  attempt at the real game was also a hole in the wall you were about to be hit
  through — punished twice for the same bad evening. They are split now.

  **A lost run costs a turn of the board and nothing else.** No shield is spent,
  so there is no limit on how many times you may fail at a game; what there is, is
  a board that is one turn closer every time you do. `next_attempt_cost` is gone
  (there is only one thing a tick can cost) and `can_log_attempt` replaces it;
  `attempts_on_shields` went with it, since no attempt is paid for with a shield
  any more and nothing on the strip goes hollow.

  **A shield stops one INSTANCE of damage** — the whole of it, whatever its size.
  A 3-damage swing breaks one shield and lands for nothing; so does a 1-damage
  one. That is deliberately blunt, and it is what makes the pool readable: three
  shields is three hits you don't take, and "which hits do these five points
  cover" is never a sum anyone has to do. It also makes a big hit the one you
  *want* a shield to meet, which is a thing to play around — a Push, a Stun —
  rather than arithmetic.

  The rule holds wherever damage lands: a follower's swing, Burn's "take 3
  Damage" bill, any `take_damage` effect, all through `_take_hit`. A `lose_hp`
  bill (an event's price, a machine's lever) is not damage and never was — it does
  not come through there and shields do not stop it. Marked still pierces. Enemy
  shields read the same rule (`_damage_enemy`): identical in practice today, since
  every hit in this game is worth exactly 1, and written that way so both sides of
  the board answer "what does a shield do" the same the day one isn't.

  Everything else about them is unchanged: granted on selection (3, or 5 for a
  Traditional), per-game pool spent before the pool that stays, and they expire
  when you report the game unless Barricade banks them.

  The word "tries" is gone from the UI with the mechanic — the manual, the card
  popup, the offering's hover line and the board's tooltips all say shields now,
  and say what one does.

---

- **Amulet pressure is BONUS turns now, not the turn count.**

  The ladder used to *be* how many turns the enemies took per game — ×1 out in
  the wilds, ×3 on the Amulet's doorstep — which quoted a stat where the player
  needed a price, and invited the wrong reading besides: that closing in makes
  the enemies act twice inside one beat. It doesn't. **Every enemy takes one turn
  per game reported, wherever the run is standing**, and closeness buys them
  BONUS turns on the end of the game — +0 / +1 / +2 — taken after every enemy has
  had its own.

  The totals are the ones the game already had (1 / 2 / 3): what changed is what
  the ladder is authored as and what the screens say. `RunDifficulty` owns
  `TURN_BASE` and `BONUS_FAR/MID/NEAR` with `bonus_turns_for_hops` as the ladder;
  `turns_for_hops` stays as base + bonus for the resolver, which counts turns
  rather than prices. The band name, colour and ladder text are all keyed on the
  bonus now, so nothing on this axis is left speaking the old units.

  **What the player sees.** The board's strip reads `⏱ ENEMY TURNS 1 +1`, and
  plain `1` in the Distant band — "no bonus" is a state worth reading as calm.
  Its three rungs are the same gauge with a clearer story: first pip the turn
  every game gives, the other two the Amulet's. Cards say the price — "Enemies
  speed up — +1 bonus turn", "Still no bonus turns" — and the resolve's counter
  names which half of the bargain each beat came from: `TURN 1 / 3`, then
  `BONUS TURN 1 / 2`. `beat_game`'s result carries `bonus_turns` so the board can
  say that without recomputing it.

---

- **A lost run gives the enemies a turn, and status goals wear their symbol.**

  **Out of shields, the board takes a turn.** A lost run used to cost a flat
  1 Health once the tries were gone, which billed the one price in the loop the
  board could not see: the enemies walking at you are the whole tension of a game,
  and running out of tries quietly stepped around them to move a number in the
  corner. Now the tick hands the stack **one turn** — the same
  `_resolve_enemy_turn` a reported game takes `enemy_turns()` of, so the ground
  burns whoever is standing on it, everything touching the front column swings for
  what its statuses make of its damage, everything behind it walks a column
  closer, and a stun costs one turn of either. It still costs Health, usually more
  than one; it costs it *through the board*, and it compounds, because the board a
  tick moves is the board the next tick moves again. Nobody holds their fire —
  that exemption is a fact about a *reported* game, and nothing has been reported.

  **A board with nothing in reach charges nothing**, deliberately: the turn is the
  cost, so a cleared stack has nothing to take and a body still walking in merely
  walks. The tick is logged all the same — it is what the escape hatch counts and
  what the pips draw.

  **The undo became a restore.** A refund works for a shield; a turn walks bodies,
  burns ground, breaks the trinkets that break on a hit and pays out whatever
  losing Health pays out. So the tick snapshots the board (`GameLoop2.serialize`)
  and the run's resources (`GameState.snapshot_run_resources` — Health, the purse,
  both shield pools, banked chests, the player's statuses, the pack) before it
  resolves, and the undo puts the whole thing back. Those snapshots are
  runtime-only, since a save carries the run and not its undo history, so a turn
  taken before a reload can't be taken back: `can_undo_attempt` says so and the
  undo button greys out with a tooltip rather than half-undoing something. The
  turn is watched, too — the board replays it with the same `animate_resolve` the
  end of a game uses, and a lethal one holds the end-of-run screen until the blow
  lands.

  Found on the way: the three attempt lists (`attempt_costs`, the payouts and now
  the snapshots) are indexed in lockstep but only the first was being cleared when
  a game closed out, which left a payout to be handed to the *next* game's first
  undo. They drop as one now (`_clear_attempts`).

  **Status goals lead with the symbol.** A status row on the checklist opened with
  its name and stack count ("Marked 3 —"), spending the widest part of a
  glanceable list saying what the art beside every other reading of that status
  already says. The row now leads with that same art and the prefix is the count
  alone ("×3 —"), with the status's own hover card on the chip so the symbol
  answers what it is rather than having to be memorised. The name comes back for a
  status with no art. Both checklists, plus the bonus, "or instead" and nullified
  rows.

---

- **The haul screen, second pass — and four things it turned up.**

  **Every chest at once.** They were drained one at a time, which is how the
  page's queue had always worked, and it hides exactly what the screen exists to
  show: when several relics land together, the thing you most need is what the
  *others* are. There is often an order — a relic that changes what a chest is
  worth should be taken before the chest it changes. So all of them are on the
  screen together, each still its own "which one of these", and a one-item chest
  lays out sideways (card left, Leave and Take stacked right) because stacked it
  was 135px and three of those put the third relic behind a scrollbar. A relic is
  **always a picture** now: both layouts drew art only when `item.image` was
  non-null, so an unarted row would have come up as a name over a gap.

  **The payout stays, and loses its buttons.** As a modal, the table emptying is
  the end of the question; here it is the opposite — the piece has just gone into
  the pack, and the pack is the reason to still be looking, because the next thing
  you usually want is to spend it. Take and "Leave the rest" go with it: the drag
  already puts a piece in the slot you want and the bin is "leave it" said with the
  hands. What is still on the table is counted on the way out, so nothing goes
  quietly. The two columns are top-aligned as well — centred, the offer floated
  down to the middle of the nine slots and its description read as having slipped
  under the pack.

  **Two things were opening underneath the screen.** The shop's item card mounts
  at CanvasLayer 122 and the screen is 128, so clicking a shelf row opened a card
  nobody could see and then produced it a screen too late; `ShopPanel2.card_layer`
  is the host's to set now. And `RewardScreen` mounts as an ordinary child of the
  page, so a chest banked mid-report — a level-up reward, Unstable Genome, a status
  paying out — was invisible until you had already left. Those land on the screen
  as chest sections, rolled on the same ladder the RewardScreen would have used.

  **A boss cancels the ways out, and now it says so.** A boss comes off the board
  on its goal alone, so an `instead` riding it buys nothing — and the way that was
  communicated was by drawing nothing at all. A Burn pip on a boss, no row on the
  checklist, no line on the card, no tick anywhere: indistinguishable from the burn
  having failed to apply. `nullified_alternatives_for` is the other half of the
  pair, and the checklist, the enemy card and the status hover all say it.

  **A status is authored per side, and the two are opposites.** Burn on you is an
  obligation that bites for 3; Burn on an enemy is a second way through its goal.
  The keyword strip under an item's description quoted the player's side, so Staff
  of Flame — "Apply +3 Burn to a target enemy" — had a footnote explaining what
  Burn does to *you*. Not a short version of the answer, the wrong half.
  `tooltip_both` prints one side when the other is inert and labels them when both
  do something. The enemy card had the same bug from the other end: an `instead`
  fell through to the clause branch and printed a clause Burn does not have.

  **A full bar means ready.** Every active was held back until the game had been
  reported — right for a Usable consumable, which wants a combat or an event around
  it, and wrong for a Charged one in the way that shows: the strip said the item
  was ready and then refused to fire it, offering "finish reporting this game
  first". D6, Staff of Flame and Mom's Bottle of Pills are all charged and all
  three do something wanted precisely while the board is live. A charge that cannot
  be spent when it is full is a charge permanently one game behind.

  **And loot is spendable whenever you want it.** The mid-report lock holds the
  pack *still* — nothing dragged, taken or binned — and it used to hold spending
  too, which was wrong twice over. Mid-game is exactly when a player knows what
  they want out of a piece: the body walking toward them is right there, a Scare
  Monster or a Scroll of Fire is the answer to it, and an unknown capsule is a
  gamble taken *because* of what is on the board. Scrolls were held back further
  still by an overworld-only rule of their own.

  The answer is a **fizzle, not a refusal**. A Use button that will not press
  teaches you the piece is unusable rather than that this moment is wrong for it.
  Only a **teleport** genuinely needs the map, and it comes back "it fizzles — you
  do not move"; every other scroll op lands fine mid-game, because the board is
  standing right there. And the piece is identified either way, since both systems
  identify before they apply anything — so the gamble still paid off. That is what
  makes a fizzle acceptable where a refusal was not: you spent the piece and got
  the information you spent it for.

  Two things fell out of that. **A relic that pays loot when it is picked up now
  pays it onto the table beside the card that paid it** — Mom's Coin Purse is four
  pills, and queueing them behind a screen the player has not left yet hid the
  payout until after the decision that earned it. And the autosave had a latent
  crash in it: the drop queue holds either shape — one entry for a game's own
  payout, the whole handful for a relic's grant — and `capture_view_state` cast
  both to a Dictionary, so a save taken with a grant still queued threw. It only
  started happening once the haul screen began autosaving on its way out.


- **A game now ends on a screen, and the Collection has a Loot tab.**

  **One screen instead of six surfaces.** Reporting a game used to fire a queue of
  unrelated questions at the player: one relic modal per defeated body, then the
  loot payout, then the event, then the shop appearing under the board, then the
  boss notice, with the toasts running underneath all of it. On a boss round at a
  hub that is five popups in a row, each re-centring on the same spot, each with
  its own Take/Leave, and nothing tying any of them to the game they came out of.

  And the first two of them opened **on top of the resolve animation**. Drops are
  queued in the middle of `beat_game` and were pumped on the next idle frame,
  while the board was still playing the strike and the advance back — the one
  place the run's consequences are ever *shown* — so you answered "do you want
  this relic" over the top of the blow that had just taken eight Health off you.

  So the haul is a screen (`PostCombatScreen`), and it opens when the board has
  stopped moving. The verdict — beaten, goal missed, or walked away, which are
  three different things. The fight in numbers, out of `beat_game`'s result, which
  until now was thrown away the moment the animation had played it: damage taken
  and blocked, goals cleared, what is still following, the tier and the board's
  growth. The relic chests down the left and the loot payout down the right **at
  the same time** rather than one after another. The hub's shelf. The boss warning
  as a banner. And **one button out**, which is the *event* when the node owes one
  — pressing it is what opens the event, so you leave the haul into the next thing
  rather than having the next thing dropped on you.

  **The sections are the real modals, embedded.** `ItemDropModal.embed`,
  `LootDropModal.embed` and `BossNoticeModal.embed` build the same cards, run the
  same selection and answer through the same signals; what they skip is the
  backdrop, the centring and the `CanvasLayer`. So the 3×3 on this screen is the
  inventory in the sense §4.3 means it, a chest is still "which one of these", and
  a boss portrait still opens its card. The standalone modals stay — that is the
  point of embedding rather than replacing — because `GameState.offer_loot` fires
  from `EffectSystem`, so an item, an event or a machine can hand loot over at any
  moment, and a payout that did not arrive with a report has no haul screen to be
  part of. `_pump_drops` suppresses itself only while a report is resolving.

  **The shelf is borrowed, not moved.** §14 chose the on-page mount deliberately —
  a shop blocks nothing and stays for the whole visit — and that is still right;
  what it never fixed was that a shop mounted below the fold on the frame you
  arrive is a shop you may not notice. So the same `ShopPanel2` node is mounted on
  this screen and reparented back under the board on the way out. The moment of
  arrival gets the shelf in front of you; the rest of the visit is unchanged.

  The way out **counts what it is about to bin**. A Legendary left on the ground
  should be a decision, not a side effect of pressing Continue.

  **The Collection's Scrolls tab is now a Loot tab**, with Scrolls and Pills as
  sub-tabs. They are one thing to the run — one 50/50 payout, one nine-piece pack,
  one window — and two top-level tabs said the opposite. Pills had no page at all
  before this, which is the half that was actually missing.

  A pill cell wears a **stand-in capsule and says so**. A pill carries no art of
  its own: its picture is the colour the run deals it out of `PillSystem.COLORS`,
  and the Collection opens from the main menu where no run has dealt one. Drawing
  each pill in some particular colour would teach an association the game
  randomises on purpose, so every cell wears the same capsule, dimmed, and the tab
  explains why. It shows **both doses** — the 5% horse roll is the same colour and
  the same identification, so a card showing only the normal one would be
  describing half of what taking it can do.


- **A piece of loot goes wherever you put it, and a use says what it did.**

  Two things the loot window was still getting wrong, both of them about the
  moment the player is actually looking at it.

  **The whole cell moves, and any slot is somewhere a piece can go.** A drag used
  to be the bare capsule following the cursor, which read as the art coming loose
  from its tile and gave you nothing to line up against the slot you were aiming
  at; it is the cell now — same border, same art, same name, at the size the grid
  draws one. And the slot it lands in is any of the nine. Free placement was the
  one thing the grid would not do, because a slot *was* an index into the dense
  `loot_items`, so a piece dragged into the far corner of an empty pack slid back
  to third place. The slot rides on the entry as `pack_slot` instead, and
  `GameState.loot_layout()` is the one place slots and indices are put back
  together — so the array stays dense and stays pickup order (which is what
  `loot_scrolls()` and the toggle's peek read), nothing in the loot code had to
  learn about holes, and the arrangement rides the save for free. A pack with a
  gap in the middle of it is an arrangement somebody wanted; the grid stopped
  tidying it away. A piece that was never placed still takes the lowest free slot,
  so a run that drags nothing sees the pack it always saw.

  **Taking a pill tells you what it did.** The use modal used to close the instant
  the piece resolved, which put the answer to *what did that do to me* in the run
  log on the far side of the page — the one place the player was not looking,
  having just been looking at the pill. On an unidentified capsule that is the
  entire minigame: the reason to swallow an unknown pill is to find out what it
  was, and finding out was happening off-screen. So a use ends on a screen that
  says it: the art, the name it turned out to have, its Preference, *what it turned
  out to be* when this use is what identified it, the effect's own lines, and where
  your Health landed when it moved. The pickers come first and the summary last — a
  request is part of what the piece did — and Cancel never reaches it, because
  backing out is not a use.

  **And every piece has something to say now.** The screen can only report what it
  is handed, and both systems return their logs *before* a request is fulfilled, so
  a piece whose whole effect is a request contributed no line at all: Teleportation,
  Telepills, Identify and Scare Monster all came out of a use reporting *"Nothing
  happens"*. `Overworld2.loot_teleport` returns the sentence it logs (with the
  distance from the Amulet, which is the fact the op is actually about), and
  `identify_scrolls_chosen` / `stun_enemies_chosen` return theirs and **name** what
  they touched — their silent `random` modes with them. Echo Chamber's replays are
  named on the outcome as well, since its copies land in the same merged logs and
  a run holding it was reading four pieces' worth of effects with no account of
  where three of them came from. Every scroll and both doses of every pill were
  taken through the real modal to check; a sweep in the suite keeps it that way as
  the catalog grows. One thing the sweep turned up: a stat dose had been saying
  *"You gain + 1 Luck"*, the sign a word away from its number — invisible in a run
  log, the first thing you read on a screen that exists to be read.

- **The loot window is a grid you handle, and the drop modal asks in front of
  it.**

  A design pass over the two inventories — the pack strip of relics, and the loot
  window that scrolls and pills moved into when pills arrived. The strip was fine.
  The loot side had drifted into being the least visible, least legible thing on
  a page whose consumables are what you spend turn to turn.

  **Loot can be rearranged, and a drop is placed rather than accepted.** The 3×3
  is `LootGrid` / `LootSlot` now, and it is the same widget in both places it is
  drawn: pieces drag between slots in the window, and the piece a game pays out is
  **dragged out of the drop modal into the slot you want it in** — the modal shows
  your pack beside the offer, so *"your pack is full"* is nine occupied slots
  rather than a sentence about something you cannot see. The buttons stay: **Take
  it** puts it in the first free slot, **Leave it** is still the answer the cap
  makes interesting. `loot_items` stays **dense** — a drag swaps two pieces or
  moves one to the end, never leaves a hole, because indices are what `use_loot`
  is addressed by. *(Superseded: a drag lands in any slot now — see the entry
  above.)*

  **Clicking a piece opens its card.** `LootInfoCard`, the twin of the relic's: a
  relic answered a click by opening its card and a pill answered a click with
  nothing at all, which is one class of object with two gestures, and the one that
  did nothing was the one whose whole subject is *what is this*. Click reads, drag
  moves, the button spends.

  **The run's alphabet has somewhere to live.** A folded *"Known this run"* at the
  foot of the window lists every colour and scroll the run has identified, with
  art and hover. The knowledge existed in `identified_pill_types` and was never
  drawn anywhere: the only time a colour was ever named was a toast that had
  scrolled away by the next game, which is an identification minigame with no
  record of itself. It **counts** the unlearned rather than listing them — naming
  them would hand back the deduction the three sitting-out colours prevent.

  **The horse dose is actually drawn oversized now.** The spec has always said the
  oversized capsule is how you know a horse pill is a horse pill; every surface
  drew loot through a *fixed* art box, which renders a 19px capsule and a 25px one
  at exactly the same size. Loot art goes through `LootSystem.art_tex` /
  `art_box`, which takes the ratio from `PillSystem.art_scale` — **measured from
  the two files**, so redrawing the art bigger draws it bigger.

  **The drop screen's pack is a live one, and there is a bin.** A full pack used
  to leave exactly two answers to a payout: leave it, or close the modal, go and
  spend something, and never get the payout back. Now every piece on that screen
  can be spent from it — a carried piece has its Use button, and spending one
  frees the slot the offer needs in front of the offer, with the drop still on the
  table because spending is not answering. The **offered piece can be used where
  it stands**, without ever being carried (`LootSystem.use_entry`): a Full Health
  that will not fit is not loot anyone should have to throw away, it costs no
  slot, and it is a real use — an unknown colour taken that way is identified,
  remembered and echoed like any other.

  And both surfaces that draw the grid now draw a **red bin** under it
  (`LootTrash`). Spending a piece is not the same as being rid of one: a pack of
  three known-Negative pills is full of loot the run will never willingly use, and
  reading the Amnesia scroll to make room is a worse answer than throwing it away.
  It lights up the moment you pick anything up anywhere in the viewport, it is a
  drop target only, and binning a carried piece asks first — it is the one gesture
  on either screen that destroys something and gives nothing back. Binning the
  offer is "Leave it", said with the hands, and asks nothing.

  **A payout of several pieces asks about all of them at once.** Mom's Coin Purse
  is four pills and Sacred Bark doubles what a grant pays; one offer per screen
  answered that by shovelling the rest into the pack and silently dropping
  whatever did not fit, which is the one thing the nine-piece cap exists to make
  into a decision. The offer is a list now — one cell per piece, each taken, used
  or binned on its own terms, scrolling past three rows rather than pushing its
  own buttons off screen — and **Take** takes as many as fit and leaves the rest
  on the table. Grants route through `GameState.offer_loot`, which rolls the
  pieces and hands them to whoever is listening and falls back to the direct grant
  when nobody is, so headless runs and the tests are unchanged.

  **And the pack that screen shows IS the inventory** — the same `LootGrid`, with
  rearranging, click-to-read, Use, the bin and the "Known this run" fold all
  working exactly as they do in the loot window. The only difference is the offer
  on the left. The fold is shared rather than copied (`LootDiscoveries.open` is
  static), since shut in one place and open in the other would be two answers to
  one question. When a payout, a full pack and an unfolded record together outrun
  a 720p canvas, the body scrolls and the answer buttons stay pinned under it — a
  modal whose buttons are below the fold looks unanswerable.

  **The loot toggle moved to the pack panel's foot**, as a thin full-width bar
  under the relics. That is its third home: at the tail of the relic row it hid
  under the toasts, and at the head it ate the left end of the strip the relics
  wrap into. On its own row it costs the relics no width, and the pack panel's own
  padding was trimmed to pay for the row — the page fits a 720p canvas with about
  five pixels to spare and the fit tests fail at +2.

  **Tab opens the pack.** The `backpack` action has been in `project.godot` since
  the combat build with nothing on the overworld listening for it — only the
  Collection, which reads it to close itself and is never on screen at the same
  time, so the key was free.

  And the rest of the pass: the **Preference** is a coloured chip on every surface
  that shows a piece rather than grey body text, on the one fact the decision
  turns on; the loot **toggle leads the pack strip** instead of trailing it, where
  it spent most of every report hidden under the notification toasts, and it
  carries the first few capsules and turns **red at 9/9**; cells are 48px art and
  11px names instead of 34px and 9px, with **two lines reserved for the name** so
  a short name stops pulling its Use button above its neighbours'; and every
  button on the loot screens is `UITheme.confirm_button` / `quiet_button` instead
  of Godot's default grey — the relic drop's take was green and 190px wide while
  the loot drop sitting behind it in the same queue was two identical grey
  buttons.

- **Pills: a second loot consumable, and the identification minigame held by a
  colour instead of by a type.**

  Ten pills (`pills2.0`), thirteen capsules, and every run deals ten of them and
  leaves **three colours meaning nothing** — which is the whole design, because
  it is what stops the tenth pill being deducible once the other nine are known.
  A pill never hides its art the way a scroll does; the capsule is the thing
  being learned. What it hides is the name and the Preference.

  **Every pill is two doses.** A drop rolls **5%** to arrive as the colour's
  oversized HORSE version, which reads its own effect column. The roll belongs to
  the piece of loot rather than to the type, so one colour can be carried both
  ways at once — and identification is the COLOUR's, so learning either dose
  learns both. Four horse doses are just a bigger number; the other four say
  something the normal dose cannot (Telepills' horse lands by distance from the
  Amulet, which is the only movement in the game that can drop you next to the
  goal).

  **Bad Trip names itself from your Health.** At or below its own damage it heals
  to full instead of killing you, and an identified Bad Trip therefore reads
  *"Full Health"* while you are in death range and *"Bad Trip"* the rest of the
  time. The label follows what the pill would DO right now, which is why two
  colours can both claim to be Full Health, and why it cannot be a stored name.

  **Bonus Shields** are the pool that is not per-game: gained off the board
  (Balls of Steel, horse Full Health) or banked out of a resolved game by
  **Barricade**, spent only once the game's own tries are gone — a lost run and
  an enemy's swing read the same order — and they never expire. They are drawn
  closest to the player, `◈` at the head of the hero's pips and on the header's
  Health chip, since a pool gained on the overworld has to be readable with no
  board on screen. Barricade's old rule (shields simply stop expiring) quietly
  made the per-game pool a second permanent pool with its own spend order; there
  is one permanent pool now and one relic that fills it.

  **Loot moved off the pack strip into a window of its own.** Nine pieces beside
  a run's relics is a second inventory wearing the first one's clothes, so there
  is a `Loot 4/9 ▾` toggle at the end of the strip's row, and it opens a 3×3 grid
  as a panel **over the board** — always nine slots, filled then empty, because
  the room left is the fact the cap makes interesting. It covers the battlefield
  rather than the offering: the pack strip stands on top of the board, so the
  window drops out of its own button, and the board is the half of the page that
  does not change while you decide which pill to take. Scrolls went with
  it — one window means one place to look — and
  `ScrollReadModal` became **`LootUseModal`**, because Echo Chamber means using
  either kind can hand back the other's follow-up.

  **`LootSystem`** owns everything that happens *around* a use: consuming the
  entry, **Echo Chamber**'s copies of the last three used, and the memory they
  read. It belongs to neither consumable system because an echo of a pill can be
  a scroll. The ordering is Isaac's — the copies fire off the memory as it stood
  BEFORE this use, so nothing echoes itself and no echo is remembered — and it
  composes with **Sacred Bark** rather than cancelling: one pill with both relics
  is two doses of it plus three echoes at two doses each.

  **Beating a game now pays one piece of loot**, a straight 50/50, asked about in
  the kill-drop queue rather than granted as a toast. Escaping pays nothing. With
  a nine-piece cap on the pack, taking loot is a decision, and a decision needs a
  question.

  Four relics move the number (Mom's Coin Purse, Mom's Bottle of Pills, Caffeine
  Pill, Lucky Foot) and one changes what spending it means (Echo Chamber). **Lucky
  Foot rerolls a Negative pill into a random Positive one — but the colour still
  identifies as what it actually is.** The relic changes the outcome, never the
  fact; any other reading starts lying to the player the moment the Foot leaves
  the pack.

  **Amnesia's horse dose takes its own name with it.** It identifies the colour on
  the way in and then forgets every identified piece of loot — and "every"
  includes the lesson taking it just taught, so the horse dose can never leave
  itself known. Its colour is learned from the NORMAL dose, which hands out a
  curse and forgets nothing.

- **The offering moved out of the overworld, and the split is finished.**

  **`OfferingCards.gd`** — 506 lines: the cards you choose your next game from in
  *both* choosing phases (the choose-your-start picker and the ordinary
  offering), the hover line under them, and the enemy portrait beside it. They
  share every widget below their two entry points because they are the same
  decision asked twice. `Overworld2.gd` is **4260 lines now, down from 5573** —
  a 24% cut across three splits, and the file is no longer dominated by any one
  mechanic.

  The page kept the three containers (`_choices_row`, `_preview`,
  `_preview_art`) and every verb a card fires on click (`open_choice`,
  `open_start_choice`, `preview_map`), so the offering decides what the cards
  *look* like and the page still decides what they *do*.

  **One behavioural substitution, and it is the interesting part.** The hover
  line's idle text differs between the two phases, which it read off the page's
  `_phase`. Rather than reach back for that, the class sets its own `_starting`
  flag in the two render entry points — the only things that can change which
  phase drew the cards. `_page.Phase.START_SELECT` would have worked (a const or
  enum does read through a `Node`-typed reference; that got checked rather than
  assumed) but it re-couples the class to the page's phase model for nothing.
  The verify pass asserts the flag flips in both directions.

- **The report checklist moved out of the overworld too.**

  The big one, and the second cut of the split above: **`ReportChecklist.gd`**,
  776 lines covering the left column in both of its states — the standing list
  while you're choosing, the tick-box report step while you're playing — plus the
  row↔body pairing that lights a goal and its enemy from either end.
  `Overworld2.gd` is **4707 lines now, down from 5573**.

  The backlog had this at 400 lines. It is 776 once `_populate_standing_checklist`
  and the binding come with it, and they belong to the same mechanic: the two
  lists are the same rows in two states and share the same container. For all
  that size it needed three things of the page — the board, the chosen game, and
  the container pair — because its seven tick-state arrays were only ever touched
  from inside it.

  **The state the tests read stayed put, as read-only properties.**
  `test_overworld2.gd` reads `_ui._verify_box`, `_ui._fulfil_checks`,
  `_ui._levelup_check`, `_ui._lit_instances` and `_ui._row_paints` straight off
  the page, 57 references' worth. `ReportChecklist` owns them under public names
  and the page publishes a getter for each, which works precisely because no test
  ever *reassigns* one — they read the array and tick the CheckBox it points at,
  which is what a player does to the same object. Not one test changed.

  Verified on screen as well as in assertions (`.claude/skills/verify/`): both
  states render, the boxes tick, and hovering still lights the body.

- **The pack strip moved out of the overworld, and a test stopped believing a
  playback is always one beat long.**

  `Overworld2.gd` had reached 5573 lines, more than double the next-biggest file,
  and the last item in [`docs/performance-backlog.md`](docs/performance-backlog.md)
  is splitting it. That file listed three candidate seams by guess. They are
  measured now — on **genuinely shared state**, the vars a region touches that are
  also touched from outside it — and the cleanest seam in the file was not on the
  list at all.

  **`PackStrip.gd`** is the first cut: the pack strip's ~250 lines of token,
  battery, counter-badge and hover building, which touched exactly `_items_box`
  and one read of `_phase`. The page still owns the container, still decides when
  to redraw, and still owns the reading card a token opens — `ItemInfoCard` is a
  page-level modal, not strip furniture. Everything a token does on click goes
  back through one of the page's public verbs (`read_scroll`, `use_item`,
  `open_item_card`), and `_refresh_items` / `item_hover` stayed put as one-line
  forwards, so not one call site moved — in the page or in the 4476-line test
  file that reads its privates off the instance.

  Two things worth knowing before the next cut, both written down in the backlog:
  **type the back-reference as `Node`, not `Overworld2`** (two `class_name`s that
  name each other are a cyclic reference Godot resolves badly), and **pass the
  phase in rather than reading it out** — `rebuild(reporting: bool)` is what left
  the strip depending on nothing about the page except three verbs.

  **And the test that only passed at one turn a game.**
  `test_the_offering_comes_back_while_the_board_still_plays` waited a fixed 1.2s
  for the board's resolve playback and then asserted it had finished. A playback
  is one beat per TURN (§7.4) at `FX_ATTACK_TIME + FX_SLIDE_TIME` = 0.89s, and
  the turn count is the run's distance band — 1 turn beyond 5 hops from the
  Amulet, 2 inside that, 3 inside 3. So the same report runs 0.89s, 1.78s or
  2.67s depending on where the random graph put the start, and the 1.2s await
  covered the first case only. It failed once here, passed on the rerun, and
  passed on the clean tree, which is exactly how this class of bug reads. It
  waits on `_resolving` itself now, with a 5.0s ceiling over the 2.67s worst
  case. Third one of these; the rule in `CLAUDE.md` keeps earning itself.

- **The ground answers for itself, a bomb is aimed at a square, and the tier
  list fits on the screen.**

  Four things that were each one step short of finished.

  **Fire lit under a body burns it now.** A tile effect landing on a cell
  somebody is standing on fires its `enemy_enters` list on the spot
  (`GameLoop2._fire_tile_on_standing`) instead of waiting for that body's next
  turn — the ground arriving under somebody is as much a meeting as somebody
  walking into the ground, and a Red Candle aimed at an occupied square used to
  read as a click that had missed. Only the *tile's* effects run, not the cell's
  unit's: the body did not step on anything, so a mine it was already standing on
  has no more reason to go off than it had a moment before. Fire that annihilates
  on arrival (onto a mine) bills nobody.

  **The ground carries a HoverCard**, the same card an enemy, an item and a
  status get, instead of Godot's grey system tooltip — art, the name in its own
  colour, what it does, and the **clock as a pip**: `⏱ 2 games left`, which is the
  one thing about a burning square that changes between one look and the next. A
  square with both a unit and a tile on it answers with **one** card, because
  "what is on this square" is one question.

  **A bomb can be spent on any square**, not only on a body
  (`GameLoop2.bomb_cell`) — which is what makes Hot Bombs a way to lay fire in
  front of the stack and Brimstone a way to aim a cross down a lane. A click on
  an occupied square still routes through the body-aimed path, so the target
  reaches the blast, the boss rule and the `bomb_used` trigger unchanged.

  **And the squares an armed verb could be pointed at are actually visible.** The
  cell picker was built out of `flat` Buttons, and a flat Button skips its
  stylebox entirely: Red Candle's eight legal cells were legal, clickable and
  completely unmarked. They are drawn now, in translucent fills over a warm ring,
  so a body standing on a lit square still reads through the wash.

  **The tier list shrinks to fit its window.** The point of a tier list is the
  comparison between its rows, and a row you have to scroll to is a row you
  cannot compare — so `TierListScreen` measures the space it was given and picks
  the largest tile size the whole board fits at, re-fitting on every rebuild and
  every window resize. About 300 beaten games fit a 720p window; past the
  legibility floor it scrolls rather than going on shrinking.

- **Tile effects and units — the board grew a floor.**

  Two things can now be on a cell that are not a body: a **tile effect**
  (something done to the ground, which stays put and acts on whoever walks in)
  and a **unit** (something of the player's standing on it). They **layer** — a
  unit stands on a tile effect — which is why they are two sheets, two resources
  and two dictionaries rather than one with a flag. Neither *blocks* anything:
  a body walks in and whatever is there reacts. Full spec:
  [§17](docs/games-first-redesign.md).

  **Fire** (`tiles2.0`) puts +1 Burn on anything that enters it *or* starts its
  turn on it. The pair of triggers is the whole point — a cell that only bit on
  entry would be free to park on, and one that only bit at turn start would be
  free to walk through. It burns for **3 games**, not 3 turns: how many turns a
  game buys is read off the distance to the Amulet (§7.4), so a tile authored in
  turns would be worth three times as much out in the wilds as it is on the
  Amulet's doorstep — the same content, strongest where it is needed least. The
  generator **refuses** a Decay cell written in turns rather than reinterpreting
  it. It ticks on every game *resolved*, beaten or missed: the ground burns for
  the time spent, not for the result.

  **Landmine** (`units2.0`) goes off under whoever steps on it — and it is a
  **proxy bomb**, which is the whole reason it is a unit rather than a one-off
  trap. It spends none of your Bombs, but everything that modifies a bomb
  modifies it, because `bomb()` and a mine now go through one `_explode`:
  Brimstone widens the blast to the row and column, Sticky stuns what survives,
  Blood Bombs pays its Health, Hot Bombs leaves Fire behind. It inherits the rest
  of a bomb's terms too — a body it destroys is *destroyed, not defeated*, so no
  drop and no gold.

  **Fire and a Landmine annihilate each other**, whichever arrived second: the
  heat sets the mine off and the blast blows the fire out. That fact is authored
  in the two sheets' `Interactions` columns — from **both ends**, because the two
  are one event and the player looks it up from whichever half they are holding —
  and the runtime unions them, so an interaction written on one side only still
  resolves.

  **The enemies route around a minefield.** `path_blockers` answers `mines` as
  well as `enemies` and `cells`, and a lane is ranked on all three in that order.
  Mines rank **below** bodies deliberately: a body in the lane is a wall that may
  never move, a mine is a toll paid once. An enemy that treated them as equally
  bad would rather queue forever behind a boss than step on a mine, which is not
  caution, it is a bug that reads as one. So the stack goes around when it has
  somewhere else to be and straight through when it doesn't.

  Four pieces of content reach the new ground. **Scroll of Fire** gained the
  middle clause its prose already promised (`apply_tile fire front`), so the
  strip that just burned the front line keeps burning whatever steps into it.
  **Red Candle** (Common, `Charged, 1`, shop) is the first item aimed at
  **ground** — `target=tile` is the tile-side twin of Staff of Flame's
  `target=enemy`, the board arms a cell picker instead of lighting up the stack,
  and `cols=2-3` fences the reach (never column 1, where it would be a free hit
  on whatever is already swinging; never the back, where nothing would cross it
  before it burned out). **Hot Bombs** (Uncommon) leaves Fire on every cell a
  blast covered — widened by Brimstone for free, since what it reads is the blast
  rather than the target, and reaching a mine's blast for the same reason.
  **Landmines** (Uncommon) lays one mine per game finished, on a cell with
  nothing on it at all.

  **Keywords.** An item or a scroll names a mechanic and has no room to explain
  it, so the card now carries a Slay-the-Spire-style strip of hover chips under
  its description — one registry (`scripts/ui/Keywords.gd`) covering statuses,
  tile effects and units alike, because from the reader's side "what is that?" is
  one question. Each kind writes its own words; the registry only finds the
  mentions. Matching is on word boundaries, so "Burn" does not light up inside
  "Burning Blood".

  On screen, a tile effect is a shallow strip hugging the **bottom edge** of its
  cell drawn **above** the bodies — above, because a fire tile under a 2x2 would
  be one nobody can see; shallow, because the point is to read the ground without
  losing the body standing on it. Units draw **under** the bodies, being on the
  floor. Neither steals a click: a per-cell hover sits in the lower layer, so a
  cell with a body on it answers with the body's card and bare ground answers
  with the ground.

  (`TileEffectData`, not `TileData` — Godot ships a native `TileData` for
  TileMaps and a `class_name` that shadows one is a parse error that takes the
  whole `.tres` folder down with it. The sheet, the data folder and the ids stay
  "tile".)

- **Marked is Burn-shaped now.**

  Its player side was a `clause` — a tax ANDed onto every enemy's goal — and is a
  **`demand`**: get X achievements, or take 3 Damage. The enemy side is untouched,
  so the status keeps the thing that made it interesting (a cost on your side, a
  payout on theirs) with the cost made of the same stuff Burn's is. The sheet's
  prose column had already said this; only the machine-readable cell was still
  describing the old one.

  The two demands differ in one place, and it is the place that matters: Burn is
  capped at 3 because its condition gets *easier* per stack on an enemy, while
  Marked's asks for more the deeper it goes on both sides and needs no ceiling.

  With that change nothing shipped has a player-side `clause` any more. The mode
  is still real and still implemented — `status_clauses` and
  `_tick_player_clauses` *are* it — so `test_statuses.gd` registers a synthetic
  status to exercise it rather than borrowing whichever shipped status happens to
  be shaped that way this month.

  Regenerating also picked up **Staff of Flame at `Charged, 2`** (down from 3),
  which the sheet had already been changed to.

- **Two ways to set something on fire, and Burn's two curves pulled apart.**

  **Burn on the player now asks for X items skipped, not 4-X** — so it costs
  *more* the deeper it stacks, and `Max: 3` is the ceiling on that. The enemy
  side keeps 4-X, which makes the two halves one rule read from either end of the
  board: Burn is bad for whoever is carrying it. Pay it down on yourself and the
  next game's asking price drops; pile it onto an enemy and its way out gets
  cheaper.

  **Scroll of Fire** (Hack, Negative) — `apply_status burn 3 player;
  apply_status burn 3 front`. The first scroll whose Effect cell is two clauses,
  and the first that burns the reader: +3 Burn on you and +3 on everything
  touching the front column. The scroll DSL grew semicolons for it (the same
  separator every other sheet's Effect column already used) and two targets:
  `player`, and `front` — the column that strikes next, tested with the same
  `in_front` the strike itself uses, so "about to hit me" and "what this lands
  on" cannot drift apart. You read it for the second half; the first half lands
  whether or not the room has anyone in it.

  **Staff of Flame** (Mewgenics, Rare, `Charged, 3`) — the first relic that has
  to be **pointed at something**. `target=enemy` is the sheet asking for a body
  to be picked rather than named by a rule, and `ItemData.wants_target()` already
  recognised exactly that word, so the item declares "aim me" in the same breath
  as what it does. The pack arms it, the board aims it — the same arm-then-aim
  bargain the Bomb makes, with the bodies lit and a Cancel that appears only
  while one is armed — and the **click** is what fires it and empties the bar. An
  item that spent its charge on the button press would be charging for a picker
  you then cancelled. A boss is a legal target, exactly as it is for a bomb: what
  a burned boss loses is its damage, not its condition.

  Alongside them, **Wand of Wishing regenerated as the sheet now has it**:
  `Usable, 1` rather than `Charged, 6`. The `.tres` had been carrying the old
  Type since before the sheet was edited — the drift only showed when the
  generator was next run.

- **Burn: a status that charges you, and a goal you can get out of.**

  Every status so far was a challenge you opted into and were paid for. **Burn**
  (Brutal Orchestra) is a debt, and it took two new modes to say so.

  On the player it is a **`demand`** — "You must skip or trash 4-X
  items/upgrades, or take 3 Damage". It is a row on every report step like a
  standing goal, and the only row whose *unticked* state does something: the 3
  Damage lands at the **end of the game, after the enemies have swung**, through
  the same resolver their swings use, so the tries that game granted absorb it
  before Health does. Answering it sheds a stack; missing it does not, so it
  keeps asking. A run the enemies already ended is never billed — there is no
  after for a game that killed you.

  On an enemy it is an **`instead`** — that body's goal grows "or instead skip or
  trash 4-X items/upgrades", and doing that clears it: same hit, same drop, same
  gold. What it does **not** do is go on the record. The enemy's condition was
  never set, so nothing is banked against the game it happened at (no "beaten in
  \<game\>", no note — the row deliberately carries no Notes button), and no
  player `clause` ticks off it either, since a goal nobody met carried nothing to
  satisfy. The two are separate lists through the whole report for exactly that
  reason. **Never on a boss:** a boss's goal is the whole of what the boss is.

  **It runs backwards, which is the design.** 4-X is 3 items at one stack and 1
  at three, so Burn gets *easier* the deeper it stacks — a fresh one you cannot
  pay bites for 3, and biting is what stacks it until you can. `Max: 3` is the
  floor under that, and the sheet's **`Stackable`** column learned to carry a
  ceiling for it, enforced on the way up for the player and for a body alike.

  Two sheet columns did real work here. **`Decrease`** ("N/A", "On Completion")
  is now the one place a status says how it depletes — the generator reads it as
  the truth and checks the older per-cell `decay` flags against it, so a status
  cannot say one thing in its column and another in a cell. And **`take_damage
  N`** joins the reward DSL as the counterpart to `lose_hp`: damage that resolves
  on the battlefield rather than a bill that comes straight off Health.

  In combat Burn **halves what the body deals** — a multiplier, so it is flat at
  every stack, and rounded the way every other hit is (2 and 3 come down to 1; a
  1-damage body is already as small as a hit gets). Nothing hands Burn out yet,
  the same as Marked: the vocabulary is there for a location, an item or an event
  to reach for.

- **Four items, two games, and the difference between a grant you keep and one
  you are renting.**

  **Lucky Hat** (+1 Luck), **Bionic Face Plating** (+3 Speed) and **Fortune
  Necklace** (+1 Gold on every game selected) are Mewgenics trinkets, and all
  three are fragile: an enemy attack that costs Health destroys them. **Ban
  Hammer** (Yet Another Zombie Survivors, +2 Bashes) rounds the set out and
  brought nothing new with it.

  The interesting half is what "passive" had to start meaning. `stat_bonuses`
  was already rented — Clover's Luck comes off with the clover — but a status
  had only one door into the run, `apply_status`, which hands it over and lets
  go. That is right for The Mark, whose Speed is yours after the item is gone,
  and wrong for a plating you can lose. **`status_bonuses`** is the second door:
  stacks held up by the inventory slot, put on by `add_item` and taken back by
  `remove_item_at`, taking back only their own share so a Speed gained any other
  way survives. The sheet says `passive_status: speed 3`; the Collection lists
  it next to the stat bonuses, because "what does holding this give me" is one
  question.

  **What breaks them is narrower than "damage" in both directions.** Shields
  absorb first (§3), so a swing they eat whole costs no Health and breaks
  nothing — the trinkets are protected by the same thing protecting you. And the
  Health a failed try charges, an event's bill, a curse's drain: all Health lost,
  none of them an attack, none of them break the hat. `health_lost` fires on all
  of it (that is what Piggy Bank is for), so `GameState.change_hp` now carries a
  `source` and `GameLoop2._take_hit` — the *only* path an enemy's damage reaches
  Health by — is the one caller that tags it as a swing. One swing that gets
  through breaks every fragile item at once.

  **Stigmata** now generates from the sheet's Effect column like everything else,
  spelling out both halves of what it pays: `gain_max_hp 2; gain_hp 2`. The raise
  fills its own container and the heal lands on top, so a full player still reads
  +2 Health — there is nowhere for the second half to go — and a wounded one gets
  four.

  **Arms of God** (Brotato, Diablo, Vampire Survivors) and **Chosen Garden**
  (Balatro) join the graph, along with Slay the Spire → **Montabi**: 854 games,
  1227 connections, and the draw.io map still agrees with the sheet about every
  one of them.

- **The UI stopped asking the host what a ⚔ looks like.**

  The item the last change uncovered, now closed. The UI is drawn out of about
  seventy symbols — ⚔ ☠ ⚡ 🏆 🎲 🍀 ⛏ ⚗ — and Godot's built-in font has exactly
  two of them (`−` and `≈`). A miss is answered by searching the **host's**
  installed fonts, during shaping, and the answer is not cached: ~2 ms every time
  a Label carrying one was created. **14.9 ms → 5.0 ms** for a Label carrying ten
  of them.

  It also means those glyphs were being drawn from whatever the player happened
  to have installed. The colour-emoji font a modern desktop ships **ignores the
  tint the theme asks for**, which is why the green SHOP badge had a blue trolley
  in it and the amber verb row had a gold trophy. They are monochrome now and take
  the colour they are given, which is what the design was always asking for.

  `fonts/` holds four Noto subsets — **72 glyphs in 28 KB**, only the characters
  the source actually draws, OFL, built by `tools/build_glyph_font.py` from the
  @fontsource packages. The script scans `scripts/**/*.gd` for what to include and
  *reports* anything it cannot cover rather than skipping it silently; today that
  is `▁` alone (no Noto web subset ships Block Elements), which still renders.

  **Three traps in what should have been a two-line change, all found by
  measuring:**

  - Declaring the subsets as theme fallbacks only got 15.4 → 12.4 ms. The base
    font runs its own system search on a miss and runs it **before** the
    fallbacks, so the expensive thing still happened. Turning that off on the
    base and putting a system-searching font at the **end** of the chain gets
    4.5 ms — and keeps the safety net, so a player's note in any language still
    renders off the tail.
  - The subsets' own vertical metrics then grew every line in the game by 9px,
    because Godot takes a font's height to be the **maximum** over the whole
    fallback chain. That grew the overworld by 63px and broke the "fits a 720p
    window" tests — which is exactly what those tests are for.
  - Matching the metrics by *ratio* fixed size 14 and broke 10, 12, 13, 15 and
    22, because Godot takes the **ceiling** of size × ratio and a rounding error
    lands differently at different sizes. The subsets are rescaled onto the base
    font's exact em grid (4096 upem, ascender 4378, descender 1200) instead, and
    a test now checks every size the UI uses.

- **The page stopped redrawing things that had not changed.**

  The last of `docs/performance-backlog.md`'s measured items: `Overworld2._refresh()`
  tore down and rebuilt the pack strip, the route strip, the board, the offering,
  the verb chips and the standing checklist on **every** loop signal, and
  `GameLoop2` emits 23 of those, several inside one resolve. **19.5 ms → 6.6 ms**
  per refresh, measured on a real run at the offering.

  **The measurement moved the whole plan.** The backlog blamed the offering cards
  and the pack strip; they are 1.5 ms and 0.3 ms. Half of the 19 ms was **five
  small verb chips** — ⛏ Bash, ⚡ Dash, ⚗ Transmute, 🎲 Scramble, 🍀 Luck — at
  10.9 ms. The same five chips in plain ASCII are 0.6 ms. The project ships no
  font file, so those glyphs miss Godot's built-in font and every newly created
  Label re-runs the system fallback search for them: about **2 ms per Label with
  a glyph in it**, paid on every rebuild. That is now item 1 of the backlog in its
  own right, since it is a cost on every screen and not only this one, and the
  fix for it is an asset decision rather than a code one.

  **Guards, not a signal split.** The backlog proposed deciding per emit site
  which parts of the page need repainting. Each of the three expensive sections
  instead keeps a signature of what it last drew and returns early when it would
  draw the same thing again. The difference matters: a split has to be re-judged
  every time an emit site is added, and forgetting one leaves a strip quietly
  showing a number that has moved — which is precisely the bug the comment on
  `_refresh_stats` records, a HUD strip repainting while the board waited, so a
  Hollow Heart off a kill-drop raised Max Health with nothing on screen saying so.
  A signature cannot rot that way: every signal still reaches every section, and
  each section still asks the same question about its own inputs. Nothing about
  the signal wiring changed, so the board's hero still repaints on `stats_changed`
  exactly as that comment requires.

  | | before | after |
  |---|---|---|
  | `_refresh_select_stats` | 10.0 ms | 0.003 ms |
  | `_populate_standing_checklist` | 3.0 ms | 0.005 ms |
  | `_render_controls` | 1.9 ms | 0.001 ms |
  | **`_refresh()`** | **19.5 ms** | **6.6 ms** |

  The remaining 6.6 ms is the board (2.3 ms) and the offering cards (1.3 ms),
  both left alone: the offering's cards carry a shop tooltip that reads live shop
  state, and a signature covering that is a wider promise than it is worth today.

  The one way a guard goes wrong is another function writing into the same
  container, leaving a signature describing content that is no longer there.
  There are exactly two, and both invalidate by hand: `_refresh` empties the
  controls row itself on the start panel, and the report step takes over the
  checklist box. Both have a test. Ten went in altogether, one per value in each
  signature, because the failure being guarded against is a value the rebuild
  reads and the signature forgot.

- **Two hot paths that were doing the work twice.**

  Items 1, 2 and 4 off `docs/performance-backlog.md`, measured before and after
  with a throwaway driver (`.claude/skills/verify/`) the same way the atlas
  numbers below were.

  **The star chart ran the whole sky once per star layer.** With a route on it
  the sky is drawn in three passes — scenery, then the roads, then the games the
  roads run between — so the corridor crosses the 700 stars it has nothing to do
  with and still tucks behind the cover art of the ones it does. That split is
  right and stays. What was wrong is how each pass found its half: it iterated
  all 852 stars and `continue`d past the ones belonging to the other pass, so
  drawing 852 stars cost 1704 iterations and 1704 `on_route()` dictionary hits,
  on every redraw, which is every pan step. The membership question is asked once
  per star now, into two `PackedInt32Array`s that each pass walks
  (`AtlasView.star_indices`). A/B'd in one process on one route: **1.245 ms →
  0.027 ms** per redraw, or 0.122 ms on the redraw right after the route moves
  and the partition is rebuilt. The four sites that invalidate the road now go
  through one `_clear_route_cache()`, because a partition outliving its route
  would draw last hop's corridor and there were three things to wipe at each of
  four places.

  **The route DAG was rebuilt by every caller that asked for it.** `bfs_distances`
  has been memoized for a long time, but the layer-and-edge assembly on top of it
  was not, and opening the map asks for it five times (the distance label, the
  ladder, the legend, and `shortest_distance` from every node card). Now memoized
  on `RunGraph` beside the BFS cache, and safe on exactly the same terms: nothing
  either depends on moves during a run — Bash takes a game out of the *offering*,
  not out of the map, and Transmute repaints which game sits on a node without
  touching an edge — so both are wiped together by `invalidate_cache()` when the
  filter changes. **0.317 ms → 0.001 ms** warm; one map open went from ~1.6 ms of
  DAG assembly to 0.012 ms. It lives on `RunGraph` rather than on the modal (the
  backlog's suggestion) because `AtlasView._build_trail` rebuilds the same route
  on every refresh too, and only the shared version catches that.

  Caching it meant the result is now a **shared** Dictionary, and one caller was
  writing into it: `route_dag_via` set `waypoint_depth` on what
  `shortest_path_dag` returned, which was free when every call rebuilt it and
  poison when there is one copy — the next unpinned caller would have read a join
  that wasn't there. It builds a wrapper around the shared arrays instead, and
  there is a test for exactly that.

  **The quadratic edge loop in the same function measured flat, and is worth
  writing down.** `Array.has()` against the next layer looked like an obvious
  linear scan inside a loop over each node's ~28 neighbours. A/B'd against the
  same route in the same process it was 0.322 ms with `Array.has()` and 0.308 ms
  with a `Dictionary` set per layer — noise. The layers of a real route are two or
  three games wide, not the 15+ the degree curve suggested, so the scan was never
  scanning anything. The set went in anyway (strictly better, measured no worse)
  but the memo was the entire win.

  **Three dead functions deleted** — `GameLoop2._pull_from_stack`,
  `Collection._item_rarity_color`, `Collection._all_enemies`. The scan that finds
  them is written into the backlog now, and comes back clean.

- **Seven Isaac relics, and the five pieces of machinery they needed.**

  Piggy Bank, There's Options, The Mark, Stigmata, Charm of the Vampire, D10 and
  Wooden Nickel had been sitting in the `items2.0` sheet with a Description, a
  Rating, a Type and an **empty Effect cell** — so the generator emitted seven
  `.tres` that read correctly on the card and did nothing at all. They are wired
  up now. Two of them cost nothing new (Stigmata is Max Health that arrives full
  plus a Bash; Wooden Nickel is a 50% `chance` on the shortest charge bar in the
  game). The other five each named a moment or a rule the games-first loop did
  not have, and that is most of what this change is.

  **`health_lost` — a hook for Health leaving, not for damage arriving.** Piggy
  Bank in Isaac reads "whenever you take damage"; here Shields absorb before
  Health does (§3), so a swing they eat whole is damage taken and costs nothing,
  and a relic paying for it would be paying for the absence of an injury. The
  card was reworded to **"Whenever you lose Health"** and the hook fires from
  `GameState.change_hp`, the choke point every drain in the 2.0 build funnels
  through — an enemy's overflow past the shields, an event's bill, the Health a
  failed try costs. It reports what *actually* came off rather than what was
  asked for, so a 5-point drain against 2 Health left is one loss of 2.

  A failed try is the one Health loss in the game that can be **taken back**, and
  the undo button would otherwise have been a coin press: tick, untick, tick,
  untick, +1 gold a cycle. `log_attempt` now measures what the tick paid out and
  `undo_attempt` hands it back, so "refunding exactly what it spent" includes
  what it earned.

  **Incremental relics, counted per copy and drawn on the art.** Charm of the
  Vampire pays every third defeated enemy, which needed both a counter and an
  `enemy_killed` hook to count (a *bombed* body is destroyed rather than
  defeated and never reaches `_defeat`, the same rule that decides whether it
  pays gold). The counter lives on the **inventory slot** — `ItemData.counter_value`,
  beside `current_charge`, round-tripping through saves the same way — and not
  on the run. That is Slay the Spire's rule and it is the right one twice over:
  two copies each count the same body once and each pay out on their own third,
  and a copy picked up mid-run starts at zero instead of inheriting a tally it
  was not present for. The number is drawn **bottom-right on the item's own art**,
  where the Spire draws it, because a relic counter belongs to the picture of the
  thing rather than to a caption beside it — just the count, since the threshold
  is what the item's text already says and only the count moves.

  **A dropped item is a chest — a Small one.** There's Options says "increase the
  chest size dropped from bosses by 1", and the build had no chest on that path
  at all: a defeated body rolled one relic and `ItemDropModal` asked Take it /
  Leave it. Restating that as *choose 1 of 1* is what let the relic exist without
  a second reward path. A boss's drop is now worth **1 chest point + 1 per copy**
  held, spent on the same size ladder a `[chest reward]` walks
  (`Data.chest_reward_sizes`), and at 2 or more the modal grows a row of cards to
  pick between — still one relic taken, still one "Leave it", because the answer
  to a chest is *which one* and not *how many*. Points past a Huge overflow into a
  second chest, so a stack keeps paying instead of running off the end of the
  ladder. Nothing changes for an ordinary body: 1 point, Small, the same single
  item and the same two buttons.

  **The D10 re-rolls the board against itself.** Every non-boss body is replaced
  by a fresh roll at *its own* tier and game type, so the board keeps its weight
  and only its faces change — the point of the relic is that the stack is a list
  of goals and one of them is a goal you cannot or will not do, not that a High
  board can be laundered into a Low one. The slot survives the swap (the square
  it stands on, and the statuses hung on it); Health does not, because Health
  here is goal completions and the goals just changed. Bosses shrug it off the
  way they shrug off a bomb. A re-rolled body can be a different *shape*, so the
  board is re-seated afterwards through the same rule a Mine-r Construction
  gain/loss uses — factored out of `sync_grid_bounds` as `_reseat_stack`.

  **`pools`, and shop items that turn up in shops.** The sheet's `pools` column
  was authored but never read. It answers a different question from `tags`
  (*where a relic is drawn from*, not what it is about), and `shop` is the first
  entry wired up: an item in it counts **double** when a hub's shelf is rolled,
  so Piggy Bank and There's Options are twice as likely to be standing at a shop
  as anything else of their rarity. A weight rather than a filter, deliberately —
  Isaac's shop pool is a separate table nothing else reaches, but against thirty
  relics and at most ten hubs a run, that would have made every shop the same two
  items every time. A shop relic still drops off a body, and a shelf can still
  come up three ordinary ones. `devil_room` and `angel_room` are stored for the
  encounters that will read them and are inert until those exist.

  Five cells of sheet-vs-`.tres` drift were folded back **up** into the
  spreadsheet on the way past (Lunch and Mango's descriptions, three blank tag
  cells) — hand-edits the sheet had never heard about, which the first
  regeneration after this commit would otherwise have thrown away.

- **The star chart stopped doing the same work twice.**

  Four fixes to the hottest loop in the project, found by measuring rather than
  reading. All four are in the per-star path the sky is drawn through, and
  together they take a redraw of the Collection's 852-star catalog view from
  **~10.9 ms of pure lookup to ~1.9 ms** — from two thirds of a 60fps frame,
  before anything is drawn, to a tenth of one.

  **`has_record(i)` recomputed a colour that was already in hand.** It is defined
  as `star_record_color(i).a > 0.0`, and the draw loop asked for both, one line
  apart — so every star made the GameStats round-trip twice. `record.a > 0.0`
  instead: **6.5 → 2.9 ms** over the sky.

  **`GameStats.get_stats` allocated a Dictionary for every game with no record**
  — which is most games — because it returns a fresh `{"beaten": 0, "amulets": 0}`
  on a miss, and both counts went through it. A pan across the chart was minting
  thousands of throwaway dictionaries a frame for two integers that are almost
  always zero. `beaten_count` and `amulet_wins` read `stats` directly now;
  `get_stats` keeps its contract for anything wanting the record as a whole.
  With the fix above, the pair costs **1.9 ms** where they cost 6.5.

  **`cover_count()` walked the whole sky on every redraw, for a HUD label.**
  It is called from `_refresh_hud`, which `_redraw` calls — so every pan step,
  zoom step and *selection change* re-counted 852 stars to decide whether the
  readout says "overview" or "12 showing art". It is memoized against the camera
  now (scale, offset, canvas size), since that is the only thing that can move
  it: **1.97 ms → 0.001 ms** on every call after the first.

  **And the per-star filter test was always true.** `passes_filter(i)` cost
  2.4 ms a pass answering "yes" 852 times: the catalog view rebuilds the sky out
  of the survivors (`_relayout` → `_filtered_ids`), so every star in `layout`
  passes by construction, and outside the catalog there are no filters at all.
  The `filtered_out` branch it fed — dimming a star in place — was unreachable
  code left from the older design where filtering dimmed the sky where it stood
  instead of re-laying it. Verified before removing: across eight filter
  settings, in both layout modes, every drawn star passes.

  **The rest of the pass is written up in `docs/performance-backlog.md`** — the
  double star sweep when a route is on the sky, `RunMapModal.map_data()` being
  uncached, `Overworld2._refresh()` rebuilding the whole page on every loop
  signal, three dead functions, and the case for splitting up a 5218-line file.

- **Nothing on the board belongs to a game any more.**

  There is no such thing as "this game's enemy". A card advertises what will walk
  on if you take it; once it has walked on it is a follower like every other body,
  and that is the whole of the relationship.

  **What that was, and what it cost.** `GameLoop2.current` pointed at the
  advertised body for the entire game, and four separate systems deferred to it.
  The board drew it in its own accent with a washed fill and a NOW PLAYING tag,
  and **refused to aim Push or Bomb at it** — so the one enemy standing right in
  front of you was the one enemy you could not remove. The report checklist gave
  it an emphasised **Goal —** box at the top and listed everything else under
  "Also cleared", as though clearing a goal you owed from three games ago were a
  different kind of act. The report panel drew its portrait beside the game's box
  art, pairing them. And `beat_game(goal_met)` folded two different claims into
  one flag.

  All four are gone. `current` is replaced by **`arrivals`** — a list of the
  handles that walked on with the game in play, kept for exactly two jobs
  (superseding them on a Scramble, and naming what landed) and consulted by
  nothing that makes a body special. `is_current` is out of `BattlefieldView`,
  `EnemyInfoCard`, `DevTools` and the board's `refresh()` signature entirely.

  **Beating the game and clearing an enemy are two separate claims now.**
  `report(beaten, fulfilled)`: pressing **✓ Completed Game** says you played and
  finished the real video game — that is what the run's beaten set, the
  repeat-visit Dash, the lifetime tally and the Amulet win read. What you did to
  the bodies is the tick boxes, one per enemy on the board, arrivals among them in
  board order. So you can finish a game and leave everything following you, or
  clear three old goals during a game you never finished, and the report says
  exactly that. It could not before: missing the goal box meant the game did not
  count as beaten either.

  **`clear_amulet` takes nothing off the board.** It used to defeat the body
  standing at the Amulet, because that body was the game's own. Whatever is
  standing there was already dealt with by the report that got you there — ticked
  or not, like every other enemy — so winning simply ends the run.

  **The report panel is the cover, centred.** The 72px enemy portrait beside it
  is gone; what is on the board is drawn on the board.

- **Hover cards everywhere, an armed Bomb, and three things that were in the
  way.**

  **Everything on the page describes itself on hover, as a card.** An enemy, a
  status, a relic and the enemy-turns readout all open something when clicked,
  and all four spent their hover on `tooltip_text` — grey system chrome with a
  wall of plain text in it, on a page that is otherwise entirely hand-drawn. The
  information was there and nobody read it. They carry a condensed version of the
  card now (`HoverCard` + the `HoverPanel` / `HoverBox` wrappers Godot's
  `_make_custom_tooltip` requires): the art, the name in the thing's own colour,
  its statuses as **pips** rather than three more lines of prose, and the one or
  two lines that decide something. A status's model comes from
  `StatusData.hover_card`, beside the string it replaces, so the board, the enemy
  card and the hero strip cannot describe the same status differently.

  **The offering gets none of it** — no card and no tooltip on an offered cover
  or a start card. The hover line under the cards already carries the enemy's
  portrait and its goal, and a popup over three covers while the mouse crosses
  them is the noisiest possible way to repeat it. The cards are for scanning.

  **Bomb is armed and aimed, like Push.** It used to fire on the button press, at
  whatever was still `selected_instance` — routinely a body clicked several turns
  earlier to read its card, so the charge went into an enemy the player was not
  looking at. Pressing `✸ Bomb` now arms it, clears the selection and lights every
  body it could land on; the CLICK is what spends the charge and disarms it. One
  press, one bomb. Arming either verb puts the other away.

  **And the instruction is the BOARD, not a caption.** The toolbar used to print
  "click an enemy" in its target slot while a verb was armed. It doesn't: the
  bodies you can click are the ones lit in `ARMED_TINT`, and a verb that has to
  caption its own highlight is a highlight that isn't working.

  **Exit Game only works on the main menu.** It is moved to the bottom-right
  corner in code, and that appended it *last* — above `%ModalLayer`, where every
  screen the menu raises mounts. So the door out of the application sat on top of
  the character picker, the Collection, the Atlas and the manual, live and
  clickable straight through their own backdrops.

  **The start picker's 🗺 Map opens the ladder alone**, no star chart. The
  question on that panel is "which of these three roads", the ladder is the answer
  to it, and 852 stars with nothing on them to orient by — the run has no position
  yet — is not. The chart is one `✦ Star chart` button away on the window itself.

  **The pack lost its "🎒 Inventory" heading**, and that turned out to be a bug
  fix rather than a tidy-up. A bordered strip of relic and scroll tiles is its own
  label, and the row it was spending was the page's entire margin: measured, the
  overworld was **626px of a 625px budget with the heading on**, before a shop was
  even mounted under the board.

  **Which uncovered a real one.** `test_the_page_still_fits_the_window_with_a_shop_on_it`
  mounted `hubs[0]` and stopped — one hub out of ten, chosen by the random graph.
  The shop's name was a Label with no clip, so its width was the hub's NAME
  length; that became the shop panel's minimum, then the right column's, and it
  took the room straight out of the LEFT column, where the checklist's goal text
  wrapped onto extra lines and grew the page. **"Enter the Gungeon", "Vampire
  Survivors", "The Binding of Isaac" and "Spelunky Classic" ran the overworld off
  the bottom of its own 720p window by up to 35px; "FTL", "Hades" and "Balatro"
  did not** — so the same bug passed or failed depending on the seed, which is
  what the intermittent failures were. The name is clipped and asks for no width
  of its own now, and the test walks every hub instead of the first one.

- **The Amulet is named from the first screen, and the header bar stopped eating
  the screens under it.**

  Four fixes to the map, the atlas and the offering, reported off one screenshot.

  **The Amulet is not a secret any more.** The choose-your-start panel used to
  give away the DISTANCE and nothing else: its cards read `5 games from the
  Amulet`, the map a card opened drew the destination as an unnamed
  `The Amulet — ???` rung that refused to open a card, and no star chart was
  raised from a start card in case the sky pointed straight at it. All of it is
  gone. `RouteLadder.node_name` names every rung, the `hide_amulet` option is
  deleted from `RouteLadder` / `RunMapModal` / `Overworld2.preview_map`, and the
  picker's heading, each card's distance line and the card's popup all quote the
  game itself (`Overworld2.amulet_name`, `_start_distance_text`). The one thing
  the flag was still doing usefully — suppressing the route pin before the run
  has anywhere to detour from — is now asked directly
  (`RunMapModal._run_has_position`).

  Choosing a start is a routing decision, and a routing decision made towards an
  unnamed box is made on the shape of the road alone. The games the road runs
  through, and the one it ends on, are the substance of it.

  **The enemy's portrait is back on the offering's hover.** It was an 84px framed
  panel with 64px art, then a bare line with no art at all — and the line alone
  lost the thing a hover is fastest at, since a player recognises a body by its
  picture long before they read its name. It is back beside the line, and it is
  **free**: the art is given a width (`Overworld2.HOVER_ART`) and takes its
  height from the row, so the hover row is the same 22px it was with nothing on
  it. That matters because the page has about four pixels of slack against its
  720p budget on its worst case (three arcade machines under the board), and a
  row that reserved 30px of height for art blew it — which the existing
  `_assert_fits` tests caught. It is hidden under the Runic Dome, on a free game,
  and on the stay-or-return pair.

  **The star chart had no way off it.** `AtlasView` is a full-screen page whose
  first row is its own header — the title, the search box, the ✦ jump buttons and
  Close. The run's header bar is pinned to the top of the screen on a layer above
  it and is opaque, so a chart drawn from y=0 had that entire row covered and no
  way back to the run but the Esc key. (A comment claimed the Atlas was mounted
  at layer 140, above the bar. It never was — it is a `top_level` child of the
  page.) The chart now starts below the bar, and its Close says where it goes:
  `←  Back to the run`.

  **And so does everything else the run raises.** `_fit_page_under_header` used to
  inset the page and nothing else; it now publishes the bar's height as
  **`ModalScaffold.reserved_top`**, and `ModalScaffold.centre` centres a modal in
  the band below it and never lets a panel's top edge start above it. That is the
  overlapped title in the screenshot: the game-choice popup grew past its nominal
  700px on a tall route, was centred on the whole viewport, and had the name of
  the game being decided about sliced off. `RunMapModal` reads it too, for its
  size, its opening position, its drag clamp and its node card. It is cleared
  when the page leaves the tree and while the bar is down, so the main menu's
  screens and the Collection are untouched.

- **The start band slid down a hop: starts are now 4–7 games from the Amulet,
  not 5–8.**

  `RunGraph.MIN_PATH_LENGTH` / `MAX_PATH_LENGTH` are 4 and 7. The whole window
  moved rather than just the floor, so the panel still spreads its cards over
  four possible lengths and still offers a genuine long/short choice — the run
  just starts closer.

  **Why the nominal number was never the real one.** The route a player walks is
  rarely the shortest one: the offering shows three of the node's neighbours
  (`Overworld2.BASE_OFFER_COUNT`) out of a mean degree near 28 on the full
  catalog, so the card that advances toward the Amulet is often simply not on the
  table. Simulated against the real graph — greedy play, always taking the offered
  card closest to the Amulet — a nominal 5-hop start costs a median of 15 games
  played, not 5.

  **What actually moved.** Almost all of it is on the SHORT card. Taking the
  shortest card offered, median games played falls 15 → 11 on the full catalog
  (12 → 10 owned-only). Taking the LONGEST card is unchanged — median 19 either
  way — because the drift above swamps the one hop the ceiling lost. So the band
  shift sharpened the rush option and left the scenic route alone.

  **And the short card is hotter now.** `RunDifficulty.FAR_HOPS` is still 5, so a
  4-hop start opens *inside* the 2-turn Closing band with no calm game at all,
  where a 5-hop start got one. Calm games over a rushing run fall from ~3 to ~0.5.
  Shorter and fought faster from the first card, which is the trade the band shift
  buys.

  The Amulet pool does not pay for it: the floor is what governs which games can
  be the goal, and lowering it only widens the pool (owned-only, the share of
  Amulets that can field the full two-genre panel goes 93% → 100%).

  One test moved with it. `test_run_map.gd::test_the_route_fits_the_window_it_opens_in`
  asserted that a fit which bottoms out at `FIT_ZOOM_MIN` must *overflow* the
  window. That was only usually true: `fit_zoom` aims at `FIT_SLACK` (96%) of the
  room, so a route whose true fit lands just under the floor is clamped back up
  and then still fits inside that margin. Rare at 5..8 depth, ordinary at 4..7. It
  now asserts the ladder FILLS the room to within the slack, which is what "the
  fit ran out of room" meant and is true of both cases.

- **Nothing spawns alone any more: every game brings an escort.**

  Combat was too easy in exactly one way. The stack only ever grew when the
  player *failed*, so a player who kept meeting goals never had a board to
  survive at all — and §7.3's footprints, §7.4's turn ladder, Stun, Push and the
  bombs were all machinery aimed at a board that was usually empty.

  Committing to a game now stands **two** bodies on it: its own enemy, and an
  **escort** rolled from the very pool that enemy came out of — same game type,
  same tier, same widening (`GameLoop2.roll_escort`). Another enemy that could
  have been waiting there.

  **Only the named enemy is the game's.** Beating the game and meeting its goal
  answers for that one alone; the escort keeps its own goal, which is an old goal
  from the moment it lands and clearable during any later game like every other
  follower's. So a game played *perfectly* still leaves one body on the board.
  The stack is the baseline now rather than the punishment — and none of it
  touches a number: no enemy hits harder, nothing has more Health, and every
  existing answer to a follower (goal, bomb, Stun, Push, fulfilment) works on it
  unchanged.

  **Two carve-outs, both so one difficulty rule is felt at a time.** A **boss
  spawns solo** — a tier change already swaps in the heavier, bomb-immune pool at
  triple gold, and doubling the bodies on that round would merge two steps into
  one wall. And **Scramble rerolls the pair**: `choose_game` supersedes the game
  in play, and the escort came with the enemy being rejected, so it leaves with
  it. Without that, a D6 charge would be a way to *buy* bodies, one per press —
  which is what `GameLoop2.current_escort` exists to prevent, and why it is
  written into the save.

  **The card promises the count and withholds the name.** The escort is rolled on
  ARRIVAL, not with the offering, so an offered card says `⚠ One more enemy spawns
  with it — which one is rolled on arrival` (the Runic Dome does not hide that —
  it was bought to hide *what* is waiting, not *how many*), and the body is named
  in the log and a notification the moment it lands. How many bodies a card puts
  on the board is part of the routing decision; which ones is not.

  Spelled out in [§7.5](docs/games-first-redesign.md) of the spec, and in the
  manual's *Enemies are goals* chapter.

  **Fixed while it was in there:** the battlefield heading counted the game in
  play twice. `_stack_summary` added 1 for the current game on top of
  `stack.size()`, from the era when that enemy waited off the field — it has
  stood on the board with everything else since §7.2, so the line read "3 closing
  in" over a board holding two. It was invisible while a playing board usually
  held one body; an escort beside it made the off-by-one look like the escort.

- **Statuses grew a combat side, Dexterity split in two, and `+X Small Chests`
  became one chest that gets bigger.**

  A status used to be goals and nothing else. It never touched a number on the
  board — that was the whole design of §13, and it is why an item, a location or
  a scroll could reach into the run's difficulty without any of them knowing what
  a goal is. That half is unchanged. What is new is a **combat side** beside it:
  three columns in `statuses2.0` (`Combat`, `EnemyOnly`, `Enemy Combat Effect`)
  and four numbers a status can now move.

  | | Goal side (unchanged) | Combat side (new) |
  |---|---|---|
  | **Strength** | difficulty increased X times | deals +X damage |
  | **Speed** | beaten in 1+(1/2)^(X-2) hours | closes +X tiles per turn |
  | **Dexterity** | X bosses beaten without getting hit | +X Shields |
  | **Marked** | you get X achievements | takes double damage, ignoring Shields |

  **Dexterity split.** The old Dexterity was a time-window buff wearing a name
  that described nothing about it. The window kept its goal, its curve and its
  reward and became **Speed** (Mewgenics); **Dexterity** is now the Slay the Spire
  relic's own reading of the word — a shield — with a boss-flawless goal of its
  own. Anything that referred to the old Dexterity means Speed.

  **A shield is a pool, not a stack count.** Applying Dexterity *grants* X shield
  points; each absorbs one damage and is gone. The body keeps its stacks
  afterwards (its goal clause is unchanged) and has no shield left — which is why
  `shield` is saved on the board entry beside `health` rather than recomputed on
  load, where it would hand back the point the body already spent.

  **A debuff is felt by whoever is carrying it.** `EnemyOnly` is set on all three
  buffs (Strength on the player would want a player attack to sit on, and this
  game has none) and cleared on Marked — so Marked on the *player* doubles the
  damage they take and takes it straight past the Shields, the tries, they were
  counting on to absorb it. That is the one place Buff/Debuff finally became a
  rule instead of a HUD tint, and it is spelled out in a column rather than
  inferred from the word.

  **The multipliers are flat and the bonuses scale.** Marked doubles at one stack
  and at four. A doubling that compounded per stack would turn a board where a hit
  is worth 1 into one where it is worth 16, off a status the player never chose to
  stack.

  Every number goes through one function per side —
  `StatusData.combat_totals(held, which)`, called by `GameLoop2.enemy_combat` and
  `GameState.combat_totals` alike — and lands in one place per direction:
  `GameLoop2._damage_enemy` (a met goal, a bomb and a scroll all resolve there) and
  `GameLoop2._take_hit`. There is nowhere for "does Marked pierce?" to get two
  answers.

  **`[chest reward]` replaced `+X Small Chests`.** Every scaling payout in the game
  used to read "+X Small Chests", which grew into X separate one-item screens each
  worth less than the last. A chest reward spends the same X as **chest points** on
  the size ladder instead — Small 1, Medium 2, Large 3, Huge 4, then greedily Huge
  plus one remainder — so 3 is a Large, 6 is a Huge and a Medium, 8 is two Huges.
  `Data.chest_reward_sizes` is the equation and `Data.chest_reward_text` the
  wording, reached from a status's reward text through a new `{X:chests}` hole
  format, so the checklist row and the reward screen quote the same chests. The
  verb payouts beside it drop to a flat `+1 Bash` / `+1 Dash`: the chest is what
  scales now.

  **Aggravate Monsters was rebuilt on Strength.** It used to arm a run-wide damage
  bonus that ticked away after a game; it now hands **+1 Strength to every body on
  the board**, which rides the enemy and never expires. Reading a Negative scroll
  is a lasting mistake rather than a bad couple of minutes.
  `GameLoop2.enemy_damage_bonus` and `aggravate()` are gone; a save written before
  this reads past those two keys.

  **Two new Slay the Spire boss relics**, both buying the same thing and charging
  differently for it. Each adds a **column and no row** — length without width, so
  the board gets deeper without the front line getting wider, which is the better
  half of Mine-r Construction's trade. **Philosophers Stone** pays for it by giving
  every enemy that *spawns* while it is held +1 Strength (bodies already on the
  board are not taxed retroactively). **Runic Dome** pays for it by hiding the
  enemy behind an offered game until you have committed to it — the hover line, the
  choice popup and the Beatable row all go dark together, and the followers already
  on the board stay visible, because the Dome only ever hid what has yet to spawn.

  On screen: the ⚔ badge and the enemy card now quote the *buffed* damage (with
  the authored number in brackets when a status has moved it), a ◆ shield badge
  sits beside the ❤ when there is one to spend, and every status tooltip carries
  its combat line at the live stack count.

- **The Steam sync is gone: Steam closed the door, and ticking a cover is one
  click anyway.**

  The owned-games list could be seeded from a Steam profile's public games page —
  no API key, just a profile name. It no longer can. Steam now answers that
  request with its **Sign In page**: HTTP 200, a 52 KB login document,
  `logged_in: false`, redirecting back to the URL asked for — and it does this
  for a profile whose "Game details" privacy is Public. There is no name, no
  setting and no header a player can change to get past it; the endpoint simply
  isn't served to anyone without a session cookie any more.

  Everything Steam-shaped is removed rather than left in place failing politely:
  the username field and Sync button, the dev-mode reply dump, the appid parsing
  and matching, and the tests around all of it. `GameData.steam_page` and the
  compendium's "Steam page" button stay — those open a store page in a browser,
  which has nothing to do with reading a library.

  What was weighed before removing it: the **Steam Web API** still works, since
  its key authenticates the caller rather than the player, but it costs the
  player a key to register and paste in; and the **local Steam install** can be
  parsed for installed games without any key, but only on the machine Steam is on
  and only for what is installed rather than what is owned. Against those, the
  tick sitting on each cover in the compendium is one click per game on a screen
  the player is already browsing. The tick won.

  `Ownership.gd` carries the whole story at the top, so the next person to think
  "we should sync this from Steam" finds out what happens before writing it.

- **The same two games stopped opening every run, and the menu lost its clutter.**

  **Starting games repeated because they were never randomised.** The Amulet is
  drawn at random from every candidate within `AMULET_SCORE_SLACK` of the best —
  but the START panel was a strict argmax: `_strict_starts_for` kept the single
  best-branching game per genre per distance, ties broken on the id, so for any
  given Amulet the two cards were fully determined. The well-connected games are
  the best start for MANY different Amulets, so a handful of them opened nearly
  every run. Measured over 400 runs of the full catalog: **63 distinct starts,
  the top ten taking 55.6% of the cards and one of them 15.6% on its own**, while
  the Amulet draw over the same runs produced 281 distinct goals.

  Starts now draw the way Amulets do — every candidate within `START_SCORE_SLACK`
  (3) of its cell's best advances to a random pick. The same 400 runs now give
  **150 distinct starts with the top ten at 32.4%**. The panel's SHAPE is
  unchanged: which genre and which distance each card offers is still ranked on
  the cell's best score, so only which game wears the card moves. A slack of 5
  measures identically, so the pools are already saturated at 3.

  **The menu.** The "A games-first roguelike" subtitle is gone. **Exit Game**
  moved out of the button column into the bottom-right corner — it is the one
  entry that isn't a way into the game, and it was sitting directly under
  Settings. The bottom-left How to Play contents panel is gone too; the button
  above Start Run was always the same door, and now it is the only one.

  **When a Steam sync fails it now says what Steam said.** The first real sync
  came back "Steam listed no games for <name>", which describes our own parse
  result rather than Steam's answer — and Steam does answer, in an `<error>`
  element it returns with HTTP 200 ("This profile is private.", "The specified
  profile could not be found."). That text is now read out and shown verbatim. A
  reply that isn't a game list at all is recognised separately, since a mistyped
  vanity name lands on a web page rather than an error document, and it says
  where to find the right name. Steam's raw reply is now saved on **every**
  failure rather than only in dev mode — asking a player to turn on dev mode and
  press another button is asking them to reproduce the failure — and the panel
  reports the path.

- **Profiles: more than one player on one install — and a tick on every cover.**

  **Save profiles**, the way Isaac and Balatro have them. The main menu grows a
  `👤 <name>` row with a **Switch** button, opening a list where you create,
  rename, delete and enter profiles. Each one keeps its own **runs, lifetime
  stats, tier list, owned-games list and run settings** (path filter, amulet rule,
  transmute rule) under `user://profiles/<id>/`; the window mode, window size and
  dev mode stay **global**, because they describe the machine the game is running
  on rather than the person playing it — switching profile to find your resolution
  changed would be a bug in every reading of it.

  The `Profiles` autoload owns the split. Stores no longer name a `user://` path
  of their own; they ask `Profiles.path()`, so `SaveSystem.SAVE_DIR`,
  `GameStats.SAVE_PATH`, `TierList.SAVE_PATH` and `Ownership.CONFIG_PATH` became
  functions — a const would have baked the first profile in for the session.
  Switching flushes the profile being left, reloads every store from the new
  directory and emits `profile_switched`.

  The failure mode this is really guarding against isn't files in the wrong
  folder, it's an autoload that **early-returns when its file is missing** and so
  keeps the last player's data in memory to hand to the next one. `Ownership` did
  exactly that; it now resets before loading, and `test_profiles.gd` asserts the
  isolation from both sides — a new profile sees nothing, and the first profile's
  data is still there when you switch back.

  An install that predates all this is migrated on first boot: the existing saves,
  stats, tier list and ownership file move into "Player 1", and the run-shaping
  keys are lifted out of the old `settings.cfg` — once, at migration, so profiles
  made later still start at the defaults.

  **"Clear All Data" is gone from the main menu**, and what replaced it is split
  by what it is *about*. The old button sat beside How to Play and promised more
  than it did — only saves, never stats or rankings — and once profiles existed
  it could have meant any of three things.

  - **Delete a profile** is on the **profile screen** (🗑), because it is a
    choice about which players exist. Never offered for the profile you are
    playing: you would be deleting the game out from under yourself.
  - **Wipe this profile** is in **Settings**, because it is about the player you
    already are — "start over as me". It empties the active profile (runs, stats,
    tier list, owned games, run settings) and keeps it. Disabled while a run is
    in progress, since a wipe deletes the save that run is running on.

  Both ask first, through a shared `ConfirmPanel`. Godot's `ConfirmationDialog`
  is a `Window`: it draws its own background from the DEFAULT theme regardless of
  the project's — setting `theme` on it does not help — so on this game's dark
  screen it arrived looking like a system error box. The replacement names the
  profile, spells out what is deleted, says it cannot be undone, and puts the
  destructive button in red beside a plain Cancel. Escape is a No.

  **The owned tick moved onto the cover art.** Every cell in the Collection's
  games grid wears a mark at the top-left of its image: a green ✔ for a game you
  own, an empty box for one you don't. On your own list it is the fastest way to
  say so — one click marks the game without opening its page, and if that game's
  page happens to be open it is rebuilt so the two can never disagree. On the
  catalog's list the mark is read-only and stops taking mouse input entirely, so
  a click there falls through and opens the game rather than hitting a dead spot
  in the corner of every cover.

- **Which games you own is now yours to answer — sync a Steam profile, or tick
  them off yourself.**

  The "Owned" column in `tools/Roguelikes.xlsx` is baked into all 849 game
  `.tres` and shipped to everyone, which made every owned-only filter — the
  path-selection setting, a custom run's library axis, the atlas's owned rings —
  a report on *one person's* shelf. `Ownership` (a new autoload) puts a second
  answer beside it and makes the choice a setting:

  - **The catalog's list** — `GameData.owned`, exactly as before, still the default.
  - **My own list** — a set of game ids kept in `user://ownership.cfg`.

  Under the second, **Settings → Which games you own** takes a Steam profile name
  (a vanity name, a SteamID64 or a pasted profile URL) and reads that profile's
  public games list — `steamcommunity.com/id/<name>/games?xml=1`, no API key and
  no account linking; the profile's *Game details* just has to be Public. Every
  appid it returns is matched against the store link the catalog already carries
  (`GameData.steam_app_id()`), which 585 of the 849 games have, and the matches
  are ticked. The panel reports what it matched *and* how many games have no
  Steam link at all, so a partial number reads as the catalog's coverage rather
  than as a failed sync.

  The rest is hand-editable: every game's page in the Collection (Tab) grows an
  **I own this** toggle, live while your own list is the source and showing the
  catalog's answer, disabled, when it isn't. Each cell in the games grid wears a
  `✔ owned` mark so you can see what's still unticked without opening it, and a
  tick repaints that one cell rather than rebuilding the grid — on 849 games a
  rebuild would lose your scroll position on every tick, which is precisely when
  you are working down a list of them. A sync only ever **adds** — a GOG, itch,
  emulated or borrowed copy ticked by hand is never wiped by the next one.

  In **dev mode**, the settings panel also offers **Save Steam's reply**, which
  writes the last reply Steam sent — headed by the URL asked for and the HTTP
  status — to `user://steam_reply.xml`. The reply is recorded before any of the
  checks that can reject it, so the dump is available for exactly the syncs that
  failed. The one part of this feature that can't be covered by a test is the
  live request itself, so when it misbehaves the artefact worth having is Steam's
  own answer rather than a description of it.

  The spreadsheet's column is never written to, so switching back restores it
  exactly and the manual list survives the round trip. `Ownership.is_owned()` is
  the single read — `RunGraph`, `RunConfig`, `AtlasView` and `SettingsModal` all
  go through it — and any move in the answer drops `RunGraph`'s adjacency cache
  the way a filter change does. One knock-on: `data/atlas_layout_owned.tres` is
  baked from the *catalog's* column, so on a player's own list the owned sky
  would draw a subgraph the run doesn't travel; the atlas falls back to the full
  sky there instead.

- **The header stops scrolling away, the road behind you stops showing games you
  have never been to, and a curse reads as a thing to do.**

  **The header is pinned to the screen.** Health, Gold, the road walked, the
  title and the `☰ Menu` were the first row *inside* the scrolling page, which
  meant the two numbers that end a run left the screen the moment you looked at
  the bottom of a tall board — and were behind every modal the run raises, which
  is exactly where Health is most worth reading (an event offering you a gamble is
  a question about a health bar you cannot see). The whole bar moved onto a
  `CanvasLayer` of its own at layer 135: over the event (123), the game-choice
  popup (124) and the map (130), under the two screens that stand in for the run
  rather than sit over it — the Atlas (140) and the end-of-run verdict (150) — and
  stood down while the tier-list board is up, since that one is a full screen with
  its own way out. The page is inset by the bar's height, so nothing hides beneath
  it, and the canvas-fitting rule measures the header alongside the page instead
  of through it.

  **…and the title and the menu keep the right-hand edge in every phase.** They
  used to start on the *left* on the start picker and jump right the moment the
  first game was taken. The road strip between them was `hide()`n until the run
  had a position, and a hidden Control takes no room, so there was nothing holding
  them out there. The strip stays mounted and expanding with nothing in it — it is
  the header's spacer as well as its picture.

  **The road walked is games played, and only games played.** The strip used to
  close on the **Amulet**, with the gap not yet covered drawn dashed. On the
  end-of-run screen that reads as a journey with somewhere to be; live in the
  header it read as a cover for a game you had never visited sitting directly
  beside the ones you had, as if it were the next stop. The Amulet is ahead of you
  and the road ahead already has two screens (the 🗺 map and the route ladder).

  **The road walked keeps its repeats.** Both strips and Run History drew from
  `visited_games`, which is a *set*: a run that went back to a hub three times
  showed one cover for three stops, so "the road you walked" was quietly the road
  you walked with the doubling-back edited out — and doubling back is a decision
  the player made and paid a Dash for. `GameState.path_taken` records the walk in
  order, repeats included, and `GameState.walked_path()` is the one
  implementation the four screens that draw this picture now share (with a
  fall-back that rebuilds the old road for a save written before it existed). The
  end-of-run road became a framed section of its own with a permanent horizontal
  scrollbar, a `9 games, 12 stops — 3 replays` count, and an `↻ visit 2` badge on
  a stop the run had stood on before.

  **A curse is a checklist row like any other now.** It used to be phrased as the
  rule it came from — "Curse of the Bell — If you don't ring a bell, spawn a
  random enemy when you report the game" — with a box that fired the penalty when
  you **checked** it. That made it the one row on the list whose tick meant the
  opposite of every other row's, and it read as a confession rather than as
  something to go and do. It is an **instruction with its price after it** now
  (`CurseData2.goal_text()`), and leaving it **unticked** is what bites:

  ```
  Poor Sleep         — don't use a rest site to replenish health  if failed, Spawn a random enemy  (3 games left)
  Injury             — don't go below half health                 if failed, Spawn a random enemy  (3 games left)
  Curse of the Bell  — ring a bell                                if failed, Spawn a random enemy  (permanent)
  ```

  Conditions authored as an absence ("you don't ring a bell") have the negation
  stripped rather than doubled, so nobody has to work out what "don't don't ring a
  bell" was supposed to mean. An empty box now means the same thing on every row
  of the checklist; only what failing costs is different.

  **Dashing lists the connected games A–Z.** A Dash is not a hand of three cards —
  off a hub it is twenty covers, and the question stops being "which of these
  three" and becomes "is the game I have in mind in here". The position-seeded
  shuffle that keeps a small offering from feeling like a menu is exactly wrong
  for a list you are searching.

  **…and dashing back to a game you have played leaves you a Dash up.** The
  offering prints `⚡ +1 DASH` on a game the run has played, and the usual way back
  to one *is* to spend a Dash, since the offering is three of a hub's twenty
  neighbours. Spend one to travel and earn one for the clear and the counter reads
  exactly what it read before: the card promised a charge and the player watched
  nothing happen. The trip is what the Dash paid for; the `+1` is what the *clear*
  pays, and the two are not the same transaction, so a return trip made by Dash
  now refunds the fare on top of the bonus.

- **A round of fixes across the screens, and one layout rule that was quietly
  cropping the board.**

  **The page could be wider than the canvas, and the battlefield was what fell
  off it.** The overworld is two columns — the offering on the left, the board on
  the right — inside a scroll region that deliberately draws no horizontal bar.
  The offering's heading is a whole sentence ("Choose where to start — three
  genres, all the same distance from the Amulet…") and it was a Label with no
  wrapping, so that sentence WAS the left column's minimum width: about 900px of
  the 1280 canvas, before the board asked for anything. The board went off the
  right edge and there was no bar to bring it back. The heading wraps now, which
  puts the page back at ~980px of minimum width.

  That is the cause; the guard against it recurring is the other half. A screen
  can now ask for the canvas it actually needs (`Settings.request_canvas_width`),
  and the stretch draws the whole page a little smaller inside the same window
  rather than cropping it. The overworld measures itself after every refresh and
  asks. Nothing is cropped whatever the board grows to, and the canvas goes back
  to 1280x720 when the screen does.

  **Settings grew a window size, and an Apply.** The display section could only
  change the MODE, and picking the mode you were already in did nothing at all —
  so there was no way to say "windowed, but at 1600x900". There is a size list
  now (fit-the-screen, 1280x720 up to 2560x1440), and an Apply that re-applies
  the section whatever it is currently set to. Every entry is still a request
  clamped to the desktop's usable rect, exactly as the default always was.

  **The manual's contents page is behind a button.** Fourteen chapter titles
  stood open in the corner of the title screen; they are one line now, and the
  corner hides itself entirely while anything is open over the menu — it is added
  after the modal layer, so it had been drawing on top of the Collection, the
  Atlas and the character picker.

  **The route ladder says how many ways there are on from each rung**, top right
  of the name, as the same `⛓ N` count the offering's own cards quote —
  `RunGraph.open_degree`, so a neighbour Bash destroyed is not counted as a door.
  And a rung OPENS: clicking one on the card popup's route raises the same game
  card the map window raises, minus the two things a preview cannot do (there is
  no chart on that screen to fly to, and no route to pin from a game you have not
  taken). The card itself moved to `RouteLadder.node_card_body` so both callers
  draw one card rather than two that drift.

  **Wording, where an event hands you something.** A curse is offered by its own
  name — "Injury: if you…, take 2 damage when you report the game · Lasts 3
  games" — instead of "Curse (3 games left): …", and an event goal is labelled
  "Event Goal:" rather than "Goal for 3 games:". The clock goes at the end of the
  sentence in both, because it is a clock and not part of the thing's name.

  **The shop's shelf is legible.** A slot was a 28px row with a 20px icon and one
  clipped line of "Name ◉ 5", so a long relic name ate the price — the one number
  a shelf exists to show. It is a small card now: art at more than twice the size,
  name and price on two lines beside it, and only the name is ever trimmed. The
  page still fits its window.

  **And a run of smaller things.** The shop's reroll now hears about Scramble
  arriving, so a charge the D6 just paid can be spent without leaving the shop and
  coming back. A machine that blows itself up inside an event has its card taken
  off the event, and leaving the Arcade Room takes its cabinets with it — precisely
  the ones it spawned, where the overworld used to clear the board outright and
  take a machine that was standing there beforehand with it. Walking out of a room
  no longer asks twice: a closing screen with nothing on it is not a beat, it is a
  second click. The returning Dash is paid for going back to a game the run has
  PLAYED, not only one it beat — the trip back is what earns it, the goal still has
  to be met on arrival. And the Collection opens in about two seconds instead of
  ten, because the Games tab was reading all 845 covers to draw the dozen cells on
  screen.

---

- **A written manual, and the menu's bottom-left corner is its contents page.**
  The 📖 How to Play button raised a "coming soon" box with two sentences in it.
  It now opens thirteen chapters.

  **What the research says, and what it changed here.** Minimalist instruction
  (Carroll's *minimal manual* work, and the tutorial-design advice that keeps
  rediscovering it) is consistent about four things, and each one moved
  something in this manual:

  * **Task order, not system order.** Chapter 1 is one whole run, menu to win,
    in the order you meet it — because a new player's first question is never
    "what is a status", it is "what do I do". The spec's own order (schemas,
    then systems, then screens) is exactly backwards for a reader.
  * **What, then how, then why.** Every mechanic is named, then operated, then
    justified, and the justification goes last so it can be skipped.
  * **Modular and self-contained.** Each chapter opens cold. That costs some
    repetition and is worth it: nobody reads a manual front to back, they open
    it at the bit they are stuck on — which is also why the corner panel lists
    chapters rather than being one more button.
  * **Error recovery is its own chapter.** "When it goes wrong" is §12 and it is
    the one written to be opened mid-run: I cannot do this goal, I already
    travelled, I am out of tries, four followers are killing me. The happy path
    is the part players work out for themselves.

  The one deliberate departure from the advice is leaning on text at all — the
  usual counsel is to teach by doing. This is the case where text is right: the
  mechanics are strategy-game mechanics (a routing puzzle over a real graph, a
  pressure ladder, a stack that compounds) and those are the ones nobody
  reverse-engineers from watching. The parts that ARE self-teaching — click a
  card and it opens, press Report and it asks — get a line each.

  **The manual cannot drift.** Every number in it is interpolated from the
  constant that governs it, and `test_how_to_play.gd` asserts the prose still
  quotes the build's own values, so a balance change fails the suite rather than
  turning the manual into a lie. It also asserts every block carries a kind the
  screen can draw, every chapter renders something, and — after this shipped
  broken once — that no raw `%d` survives into the prose: GDScript's `%` binds
  tighter than `+`, so a format operator on the end of a concatenated string
  formats only the last fragment.

  **Where it lives.** `HowToPlayText.gd` is every word, as data. `HowToPlayScreen.gd`
  draws seven block kinds and reads none of them. The menu's corner panel is
  built from the same array and opens chapters **by id**, so inserting a chapter
  in the middle cannot repoint the buttons under it.

---

- **The event line came off the cards, and a shop is now what happens instead of
  an event.** Two halves of the same correction.

  The card's popup carried `✦ An event fires here once the game is played.` —
  the last survivor of the era when placement was hashed onto particular nodes
  and routing towards an event was a decision. Every game pays one now, so the
  line was on all but two kinds of card and said nothing on any of them: **a
  fact that is always true is not information.** It is gone.

  And at a **hub** it was worse than uninformative, it was wrong-in-waiting.
  Both a shop and an event queued on the same arrival — the shop mounting under
  the board, the event opening a modal over it — so the shop the player had
  routed towards was something they had to dismiss an event to reach. A hub
  already *is* the thing that happens at a hub. `EventSystem.roll_for_arrival`
  now returns null at one, so the rule holds for every caller rather than for
  the overworld only, and it reads off the game actually PLAYED at the node:
  transmute a hub and the shop leaves with the game it belonged to, so the spot
  goes back to paying an event.

  What a card says about events is now what a hub card says. The `🛒 SHOP`
  flag's tooltip and the popup's shop row both spell out the trade — "no event
  fires here, the shop is what happens instead" — because it is the one way a
  hub costs differently from every other card on the board. The connection line's
  two headings became **exclusive** for the same reason: a hub neighbour counts
  under 🛒 and never under ✦, where counting it under both promised the same
  neighbour twice.

---

- **A card now says when the spot is not playing its own game, and the route
  says where the shops are.** Two small things the popup and the map could not
  answer, plus the spreadsheet's blind spot behind them.

  * **Transmuted, and what it was.** A transmuted node keeps its place on the
    graph and plays something else — but the card it opens speaks entirely for
    the REPLACEMENT: its cover, its type, its tries, the enemy standing there.
    The one fact it could not state was that it is a replacement at all. It now
    carries `⚗ Transmuted — was <game>` under the cover, and the tooltip says the
    part that actually decides the route: the connections are the OLD game's, so
    the ladder below is still the old game's road.
  * **🛒 on the rungs.** `RouteLadder` flags every rung a shop stands on, so both
    the 🗺 map window and the ladder inside a card show where the shelves are —
    "one step longer but it passes a shop" is a routing question and the ladder
    is where it gets asked. Read off the game actually PLAYED at the rung, not
    the rung's id: a transmuted spot plays an off-map game and off-map games are
    never hubs, so the shop leaves with the game it belonged to.
  * **The legends had to get SHORTER to fit it in.** Spelling out "🛒 = a shop
    stands there" under the map wrapped the hint to a second line, which cost the
    ladder above it enough height to push its zoom-to-fit past the legibility
    floor — caught by `test_run_map.gd::test_the_route_fits_the_window_it_opens_in`,
    which is exactly the failure that test exists to catch. Both legends are now
    terser than they were before the marker was added to them.

  **The Map Analysis sheet was reading 819 of 849 games.** `GAMES = 820` was
  written as a range with headroom and had quietly been overtaken by the
  catalog, so every degree, median, hub and genre count on the dashboard was
  computed over a truncated sheet. Ranges are 950/1400 now.

  With that fixed, the dashboard learned the distinction the game actually runs
  on — **owned against everything**. A run draws from the owned catalog
  (`RunConfig`'s default library), which is a little over half the sheet, so a
  hub count that does not say which catalog it means answers no question the
  game asks. Genre, degree bands and the per-year block each carry an Owned
  column beside their total (genre also gets Owned % and an All row), five new
  headline measures cover the owned catalog's size, share, average degree,
  junctions and dead ends, and there is a second hub table: **the 15 biggest
  hubs you own** — which is the shop map in table form, since a shop stands at
  each of them. The charts read the new columns as a second series rather than
  as new charts, and all eight now stack in one column: tiling them two and
  three across put them over the year and edge-span tables the moment those
  tables grew a column.

---

- **The shop had the same disease, worse — and it was there first.** A hub's
  shelf of three cards ran the page to **1231px inside a 688px window**, which
  predates machines entirely: anyone standing in a shop has been scrolling the
  overworld since shops moved onto the page.

  Measured the same way as the machines, and fixed the same way. A shelf item is
  now a **row** — thumbnail, name, price, dimmed when you cannot afford it, kept
  in place and greyed when it is sold — and the card it used to draw on the page
  opens over it on click, Buy button and all. Buying closes the card, because the
  purchase is the answer to the question the card asks. The shop's title, its
  "what's left" line, the purse and the reroll used to be a header block and a
  footer row: 90px of furniture around 30px of shelf. They are one line now.

  Two sizing lessons, both of which cost a measurement to find:

  * **A Button's minimum size is its content.** The rows are given a width, but
    one long relic name quietly pushed a row past it and the flow — measured to
    the pixel — wrapped the shelf onto a second line, undoing 34px. `clip_text`
    pins the row to the width it was given.
  * **The floor has to fit the width the column actually hands over**, which is
    less than the column's own width by the panel's padding. Measured exactly, a
    single rounding pixel wraps the line.

  A hub's shop now fits the window (669 of 688, from 1231). The one case still
  over is a hub carrying a shop AND spawned machines at the same time, which
  runs about 38px long.

- **The machines under the board no longer push the overworld off the screen.**
  Three of them ran the page to **1674px inside a 688px window**; it is 680 now,
  at every board size.

  The overworld is built to fit a fixed 1280x720 canvas — `stretch/mode` scales
  that box into whatever window you use, so a 2560x1440 monitor gets exactly the
  same 720 of vertical room a 720p one does — and the page uses 683 of it with
  **five pixels to spare**. There was never room under the board for a panel.
  A full `ObjectCard` is 341px: the art, the prompt, and two buttons each with a
  cost line and a ☠ warning under it.

  Three things were wrong, and all three are fixed:

  * **The board never gave anything up.** `FIELD_HEIGHT_BUDGET` is tuned so the
    board alone fits 720p, and it stayed at that budget with a shop or a rank of
    machines mounted below it. There is now a second, tighter budget in force
    while the board is SHARING ITS COLUMN (`set_sharing_column`), worth 119px on
    a 4x4 — and the board springs back to the full one when you travel on. It
    binds down to `CELL_MIN`, which is the floor and stays the floor: the board
    is readable or it is nothing.
  * **The flow container wasn't flowing.** The panel's `HFlowContainer` sizes to
    its column, the column sizes to its widest child, and the board narrows as it
    shrinks — so the column followed the board down to 443px and every machine
    wrapped onto a line of its own. The row now has a floor of two cards' width.
  * **The page was carrying the whole card.** It carries a **30px row** now —
    art, name, and the one fact worth reading without opening anything ("Jammed",
    "holds 37 gold") — and two rows fit across the column, so three machines are
    two lines. Clicking one opens the SAME `ObjectCard` over the page, buttons,
    cost lines and warnings intact. Nothing was cut; it moved one click away.
    A machine whose lever would end the run carries the ☠ on its row too, so the
    warning is on the page and not only behind the click.

  Click-outside closes a machine's card, unlike an event's: an event is a
  decision with a price on both sides, and a machine asks nothing of you.

- **An event can kill you, and now it says so and ends the run when it does.**
  Two halves of the same hole.

  **The run ends at 0 Health, wherever the 0 came from.** `GameLoop2` only ever
  checked for death at the two places it knew about — a lost try paid in Health
  (`log_attempt`) and an enemy's hit (`_take_hit`). Every other Health cost goes
  through `EffectSystem`, which moves the number and says nothing, so reaching
  into Scrap Ooze on your last point, one dip too many in Abyssal Baths, or the
  Blood Donation Machine's lever left the player standing at **0 Health with the
  run carrying on around them**. The loop now watches `GameState.hp_changed` and
  ends the run itself, through the same `_finish_run` every other ending uses —
  so the verdict screen, the history record and the cleared autosave all happen
  exactly as they do when an enemy lands the blow.

  The check is **deferred by a frame**, because a choice's effects are applied as
  a batch: a cell that spends Health and gives it back would otherwise read as
  fatal on the frame between the two. Where the batch LEAVES you is what counts.

  **A gamble that could kill you says "might".** The certain cost and the
  possible one are two different questions, and the player is owed both.
  `health_cost` still answers the first — what a press definitely spends, which
  is what says *"this will kill you"*. `possible_health_cost` answers the second:
  every `roll` in the effect list firing, plus the worse of a two-sided
  `chance`'s two branches, since a two-sided roll pays one of them whatever
  happens. When that worst case would end the run but the certain cost would
  not, the button reddens and the line under it reads *"☠ This might kill you."*
  — never both warnings at once.

  Same red either way, deliberately: the distinction the player acts on is in
  the words, and two shades of red is a difference nobody can read at a glance.
  The cost line stops just short of flat `DANGER` for a maybe, because it is a
  weaker claim. No authored event or object gambles with Health today — every
  `chance` payload in the sheet is a reward — so this shows up the day someone
  writes `chance 40% -> gain_chest small 1 else lose_hp 4`, and the tests build
  those choices by hand in the meantime.

  **A fatal press is painted as one.** `EventSystem.is_lethal` and its ☠ warning
  already existed, but the warning was a line of red text under a button that
  looked exactly like the safe one above it. A choice that would end the run now
  wears the warning itself — blood-dark fill, `DANGER` border, red label — in the
  event modal and on an object's card alike (`UITheme.lethal_box`). It is still
  **not disabled**: these are push-your-luck machines, and taking the decision
  away at the moment it gets interesting is worse than the death. An object's
  lever only reddens while it is actually offered — a jammed machine cannot carry
  out the threat.

  The event standing open when the run ends is **dismissed rather than closed**:
  closing one runs the chain that follows an event — refresh, autosave, the hub's
  shop — and the run it belonged to is over.

- **Fixed: a card popup could open five times taller than the window, with its
  buttons off the bottom of the screen.** Clicking a game on the start picker
  opened a `GameChoiceModal` that painted as a black screen with a route graph
  floating in it and nothing clickable anywhere — the run could not be started.

  On its FIRST frame the popup's content asks for an enormous minimum size: the
  labels have not wrapped yet and the route ladder has not been zoomed to fit
  (`_settle` runs deferred, after the panel has been laid out). The start
  picker's ladder is the worst case in the game, since its route runs the whole
  depth of the run — 1409×3832 inside a 1280×720 window. Godot grows a Control
  on a non-container parent to its content's minimum and never shrinks it back,
  so when the minimum dropped to a sane 1140×664 one frame later the panel
  stayed 3832 tall, and `centre` dutifully centred it: header off the top,
  Back / Start two thousand pixels below the bottom.

  `ModalScaffold.centre` now re-fits the panel to its combined minimum on every
  shape change, not only for the panels that asked to be content-sized. A fixed
  size is safe because it is written to `custom_minimum_size`, which is part of
  that minimum — the panel cannot shrink below what its caller asked for, and it
  can still grow when its content genuinely needs the room. The `FIT_CONTENT`
  meta the old two-branch version needed is gone with it. This is the moment the
  transient lets go: `minimum_size_changed` already fires exactly there.

- **A wordless event stacks its art over the choices.** The Arcade Room's
  `Prompt` and both `Result` cells are now blank on purpose: it is a room you
  walk into, a picture of a room, and two buttons — the prose it used to carry
  was describing what the illustration already showed.

  Blank cells were already legal (`parse_result_cell` returns an empty ladder,
  and `result_for` reads it as ""), but the modal was not built for an event with
  nothing to say. It painted the prompt Label unconditionally, so an empty one
  still claimed a line of height above the choices, and it put the illustration
  in its usual **left column** — which exists to keep a page of prose off the
  bottom of a 720p viewport, and with no page left a picture standing next to two
  lonely buttons in a half-empty column.

  So a blank `Prompt` now **stacks**: the art goes above the choices, centred and
  capped at 190px tall (the side column's 460 is affordable only because it costs
  no vertical room), and the buttons sit under it. The prompt Label is skipped
  when there is nothing in it, and the rule that separates a printed outcome from
  the prompt is skipped when there is no prompt above it to separate.

  The layout is decided **once, when the modal opens, from the `Prompt` alone** —
  a wordless event whose `Result` prose prints later keeps the shape it opened in
  rather than shunting its picture sideways mid-event.

- **Objects, an event after every game, and Luck that does something.**

  **✦ Objects (`objects2.0`).** A new content kind: a **machine you stand in
  front of**. Same authored shape as an event — one row, a prompt, choices in
  numbered column groups, Effect cells in the same reward DSL, resolved by the
  same `EventSystem` calls — and a separate kind for three reasons. An event is a
  room that opens, is answered and is over; an object **persists** while the run
  is on that game and ends when you travel on. An event arrives on its own; an
  object is **spawned**, and several can stand there at once. And an object is
  **stateful**: it jams, it gets blown up, and one of them keeps a bank that
  outlives the run.

  Where it draws depends on what spawned it. Spawned by an **event**, the
  machines are laid out *inside that event's modal* — the Arcade Room **is** the
  room the cabinets are in, so they are in there with you and the room's own
  `Leave` walks you out of both. Spawned by **anything else**, one stands under
  the board in the space a hub's shop takes, on the same argument the shop is
  there for: the run's rhythm is report the game → see the board → choose where
  to go, and neither a shop nor a machine may interrupt it.

  A machine's unavailable buttons are **drawn and greyed rather than dropped**,
  which is the one place an object's UI departs from an event's on purpose. An
  event's options are a list of things you may do; a machine is a physical thing,
  and its buttons do not vanish because you cannot afford them. The refusal goes
  *on* the button — **"Jammed"**, **"Full"**, **"Needs 1 Bomb"** — because the
  reason is the whole of what the player wants to know, which is also why
  `not_jammed` and `bank_space` are two gates and not one.

  **🩸 The Blood Donation Machine**, from Isaac, and it keeps Isaac's silence: no
  prompt, just the thing and two buttons. Pay 1 Health for 1 Gold as often as you
  can pay, with a **6.7%** chance per press that it bursts and pays a Blood Bag
  or an IV Bag instead of the coin. Or spend a Bomb for **2-4** loose pickups,
  each independently a heart or a coin. The button quotes both sides of the roll
  — `-1 Health · 93.3%: +1 Gold · 6.7%: +Blood Bag or IV Bag` — which needed two
  new things in the DSL: fractional percentages (one-in-fifteen is 6.7%, and
  rounding it would make the number on the button not the number that gets
  rolled) and a `chance … else …` form, because a gamble that pays nothing on a
  loss cannot say what this machine does.

  It is **not** gated on having Health to spare — Isaac lets you kill yourself on
  one of these and so does this. Taking the button away at 1 Health would remove
  the decision at exactly the moment it got interesting, so the warning does the
  work instead: the cost line **reddens** as the press gets closer to lethal, and
  says so outright — `⚠ You can die here` one press early, `☠ This will kill you`
  on the press that would. It is general rather than the machine's own, so
  Abyssal Baths' Linger reddens too, before its prose gets round to warning you.

  **🪙 The Donation Machine.** Gold in, and it does not come back out. The bank
  is **persistent across runs** (`GameStats`, `user://game_stats.json`), holds
  **999**, and is the only number in this build deliberately not about the
  current run — a bank you could empty by starting a new run would not be a bank.
  Each coin rolls **5%** for a point of Luck and **`{1+X}%`** to jam, where X is
  coins already in *this visit*, so the jam chance climbs 1%, 2%, 3%… while you
  stand there and resets when you travel on. Two independent rolls on one coin is
  what the new **`roll`** clause is for: `chance` is a cell's one headline gamble
  (it takes the `->` payload, prints the Chance Won / Chance Lost prose, and
  closes the thing), where a `roll` is a side effect that either fired or didn't,
  and you may have as many as you need. A jam is permanent for the run and the
  machine still turns up taking nothing; **bombing** it pays 2-5 gold out of the
  bank (capped at what it holds) and takes every donation machine off the run.

  **🕹 The Arcade Room** is the event that spawns them: a gold to enter, 2-3
  arcade-tagged machines inside, and a `Leave` that walks you out. Each slot
  rolls rarity independently and falls down the ladder when a rung is unstocked,
  so the same roll an item reward walks decides what is in the room. Duplicates
  are fine — an arcade with two Blood Donation Machines in it is an arcade — but
  never two Donation Machines, which would be two faces of one bank and the
  second a way around the first's jam.

  **✦ An event after every game.** Events used to hang off dead ends, with
  placement **hashed** from the node id and the run seed so an offered card's
  `✦ EVENT` badge could not change under the player. Both are gone. One fires
  after **every** game the run plays — win, loss or escape — because the games
  this is a graph of are hour-long roguelikes, and what the run needed was
  something to do between two of them.

  Which one you get is dealt from a **per-rarity shuffle bag**: roll the ladder,
  draw from that rarity's events not yet seen this run, reshuffle when it empties
  (never opening the new bag on the event that closed the old one), and **skip**
  an event gated out right now rather than burning it. Each **game** pays one
  event and is then spent, so walking a two-node loop is not a faucet; a
  `play_game` **detour** pays none, and neither does the Amulet.

  The `EVENT` badge came off the cards with the placement that justified it —
  with an event after every game there is no subset of nodes to badge, and no
  honest answer to "which event is over there" before the run arrives. The card's
  popup now says only that one *will* fire, and says nothing once that game has
  paid. `Limit` is gone from the sheet, and `Where` is blanked but kept for the
  per-location work.

  **🍀 Luck, rebuilt.** **Every point buys one more roll, and the better result
  is kept.** At 1 Luck a 25% chance is really 43.75%; at 3, 68%. It compounds
  rather than adding, and negative Luck is the same machine reversed. What it
  replaced was a 10%-per-point chance of *advantage*, which at a single point did
  nothing at all nine times in ten — not a tuning difference, but the difference
  between a stat you can feel on the first roll after picking up a Clover and one
  you could hold for a whole run and never observe.

  A reroll only means something when a roll has a side the player wants, so every
  call site **declares its direction** and the ones with no honest answer opt
  out: `HIGH` for the rarity ladder and a chest gamble, `LOW` for the Donation
  Machine's jam, `NONE` for which of the twelve Commons you drew or whether a
  burst machine dropped a Blood Bag or an IV Bag. The case that reads backwards
  is the Blood Donation Machine's explosion, which is `HIGH`: bursting pays a
  relic where the loss pays a coin, so Luck makes it *more* likely to go off in
  your face.

  Luck rides on **`Data.roll_item_rarity`** rather than at the call sites, which
  is what makes "it affects every roll" true without thirty places remembering
  it — item rewards, chest sizes, scrolls, shop stock and the object pools all
  walk that one ladder. Odds shown to the player are the ones Luck **will
  actually roll**: a button that said 6.7% to a player holding a Clover would be
  lying to them about the thing they bought it for.

  **Three new items and three new games.** The **Clover** (Uncommon, `+1 Luck` as
  a passive bonus, so it goes with the item), and the two Event relics the blood
  machine bursts: the **Blood Bag** (+2 Max Health, +8 Health) and the **IV Bag**
  (spend 1 Health for 1 Gold, **unlimited uses** — `Usable, 0` in the Type cell,
  where Ride the Bus is `Usable, 1` and is destroyed after one). Genome Guardian
  2, Inkshade and Netherworld Covenant join the catalog with their connections.

- **A run you can build, and the road you walked put at the top of the page.**

  **⚙ Custom Run.** The catalog is 846 games and the only say you had in which of
  them a run was made of was one global switch, three values wide. "A deckbuilder
  run", "only games I have never beaten", "send me at Balatro", "a short one" are
  all the same wish and none of them could be asked for. So: a setup screen off
  the main menu, and a `RunConfig` autoload behind it.

  It carries **three filters, not one**, because the three questions are
  genuinely independent — what **the map** is made of, which of those may be
  **the start**, and which may be **the amulet** — and the interesting runs come
  from the three disagreeing ("any map, a deckbuilder start, an amulet I've never
  won on"). Each has the same four axes: library, genre (a multi-select, since
  "Action or Deckbuilder" is a run someone wants and a dropdown cannot say it),
  your lifetime record, and a release-year range. The start and amulet filters
  select from **inside** the map rather than beside it, so a start filter can
  never offer an opening card no route could leave.

  Under them the **run length** — how many games from the start to the Amulet,
  which used to be a pair of constants — and an optional **named target**, which
  composes with the band rather than overriding it: name Balatro and set 4–6 and
  you are offered starts four to six games out from Balatro. A named target
  outranks every filter beside it, including `exclude_beaten_amulets`: you said a
  game, and a general preference does not get to overrule a specific instruction.

  Each column prints the count of games that survive it, live, which is what turns
  "is this run even possible" from something you discover by pressing Begin into
  something you read while you are choosing. Begin is disabled only for the things
  that genuinely cannot produce a run — a map filter that leaves nothing, an
  amulet filter with no game behind it, a target its own map excludes. A nine-game
  map is a warning, not a refusal; it is a strange run and it is a run. One
  warning is worth naming: the opening panel offers **one card per genre**, so a
  single-genre map opens on one card, and the screen says so before you take it.

  The filters ride in the **save**, because on a custom run the filters *are* the
  map: resumed without them the graph rebuilds off `Settings` and the run comes
  back standing on a node the new graph may not have.

  **The Continue list says which run a save is.** A custom run that reads exactly
  like an ordinary one on the save list is a run you cannot tell you are about to
  resume — and it is the one fact about a save that changes what resuming it
  means. Each row now carries its own `⚙` line ("map: Deckbuilder · start: never
  beaten · 4–6 games") built from the filters stored in that save, not from the
  live `RunConfig`, which is describing whatever run happens to be in memory.

  **And the suite is all green, with no Risky.** Two tests used to early-`return`
  when the run's random graph did not reach the case they were about, so *which*
  test reported "Did not assert" varied between runs and the noise was documented
  as expected. Neither needed to be that way. The Atlas's path-order test walked
  from wherever the run's random start landed and took the first unvisited
  neighbour it found — a dead end waiting to happen, since `visited_games` is a
  set and a walk that wanders into the fringe has nowhere left to go; it starts at
  the best-connected game in the catalog now and steers toward degree, so the case
  is reached every run. The route-map's fit test simply asserts the *other*
  branch: a route too big to fit legibly should bottom out at the legibility floor
  and scroll, which is a fact worth pinning rather than a reason to assert
  nothing.

  **And the road you walked is at the top of the screen.** The end-of-run screen
  has always drawn a run as a line of covers with arrows between them closing on
  the Amulet, and it is the clearest picture of a run this project has — shown
  once, on the screen that tells you it is over. It is in the header now, live,
  for the whole run: the games played, then a dashed arrow to the Amulet. The
  checklist says what you owe, the board says what is closing in, the route ladder
  says where you could go; none of them said where you have *been*, which is what
  a roguelike run actually is. The title gives up the centre for it and takes the
  right, which is the honest ranking of the two — the title is decoration and the
  strip is state. The covers are small and carry no name (that is on the hover)
  because the strip shares one 1280-wide row with the health chip, the gold chip,
  the title and the menu, and the page underneath still fits 720 without
  scrolling — which the three fit tests confirm it does.

- **Three new robots, a start that is a game, connections you can count, and a
  star chart that stops decoding the catalog to draw a dot.**

  **The start is the run's first game.** Taking one of the three opening cards
  used to be a free move: you landed on the game, nothing spawned, no tries were
  granted, and the run's first real game was whatever you travelled to from it.
  That made the opening decision cheap — three roads, no cost, and the thing you
  were actually choosing (which genre's enemy you would face first) happened one
  click later against a card you had not seen when you chose. Now the start
  *rolls its goal-enemy*, stands it on the board, hands over the game's tries and
  drops the run straight into the report step. The card opens the ordinary
  `GameChoiceModal` first — the enemy, its goal, the tries, the route, the
  connections — so nothing about it is a surprise. **Bash and Transmute are
  withheld there**: they reshape an *offering*, and three roads out of one run is
  not one. The run now opens with something to go and play.

  **Every card says how many doors it opens, and how many of them are worth
  walking through.** Above the cover, before anything else: `⛓ 14 connections ·
  ✦ 2 events · 🛒 1 shop`. Routing was the one decision the popup could not
  answer — it drew the shortest path to the Amulet beautifully and said nothing
  about how much *choice* the next node would give you, which is the difference
  between a hub and a corridor. Counted off `RunGraph` rather than off the
  sheet's raw `games_influenced`, so the number is doors this run can actually
  use: the filter's, the main-component prune's, and Bash's removals are all
  already taken out. Event placement is hashed off the node id, so quoting the
  count early gives away nothing that opening that neighbour's own card wouldn't.

  **Punch Off fights back.** "The Constructs turn to you menacingly!" used to be
  prose over a button that cost nothing up front, which made *I Can Take Them*
  the obviously correct press on a dead end — the one place the event format says
  an event may bite. It bites now: `spawn_enemy tag=robot 1` peels one of the
  Constructs' kin off and puts it on the board, and it is still following while
  you go and beat a mecha roguelike for the payout. Two fronts, which is what "I
  can take them" ought to have to mean. The `tag=` is new on the token and is the
  point of it — a plain `spawn_enemy` conjures whatever the roster hands over,
  which in a scene that has just told you exactly what is standing in front of
  you is a Leprechaun walking into a robot fight. The generator checks the tag
  against the `enemies2.0` Tag column, and a tagged roll widens by *difficulty*
  rather than by dropping the tag: the tag is what the row promised.

  **Three robots to be that robot** — Punch Construct (Slay the Spire 2), Love
  Bot and Robo-Cat (Mewgenics), from the sheet, with art. The Tag column already
  spoke in comma lists for the enemies that are more than one thing; `has_tag`
  now reads it as the set it always was, so Robo-Cat answers to `cat` and to
  `robot` both.

  **The Steam page is its own shortcut in the Atlas and the Collection.**
  `GameData.launch()` prefers the local install and only falls back to the store
  page — right for "play this", and it meant that for every game the player owns
  the Steam page had no way in at all, while for the ~800 they don't it was the
  only thing behind the entry. It is a separate button now, wherever a game is
  being *read* rather than played.

  **And the Atlas stops decoding the catalog to draw a dot.** The stutter had one
  cause, and it was a HUD label. `cover_count()` — "12 showing art", refreshed on
  every redraw, which means on every pan and zoom step — asked `shows_cover()` of
  all 845 stars, and `shows_cover()` answered by *loading the cover to measure
  it*. Panning the chart therefore walked ~200 MB of box art through the image
  decoder a few stars at a time, forever, because there was always another star
  that had not been asked yet. Two changes: a star answers "definitely too small"
  from its packing radius alone (the widest a cover can be for a given radius is
  fixed arithmetic, no art needed), and the count is bounded to what is on
  screen — which is also the more useful sentence. The per-star id conversion the
  draw loop repeated six times a star, three passes a frame, is now done once per
  sky. Nothing derived from the run or from the lifetime record is cached: those
  move from places that have no reason to tell a star chart about it.

- **A pass over the things the page gets wrong: scrollbars, where a modal opens,
  and what you can point at.**

  **The overworld never draws a horizontal scrollbar again.** The page is laid out
  to fit its width, so a bar under the whole thing was never the answer to
  anything — it is chrome that turns up when a layout hiccups (a canvas that has
  not settled into the window's aspect yet) and then sits there for the rest of
  the run. The axis is `SHOW_NEVER` rather than `DISABLED`: still scrollable by
  wheel and by code, so nothing is ever clipped out of reach, it simply never
  draws the bar.

  **The scrollbars are dressed in the project's own palette** — a dark inset
  trough and an ember grabber that lights under the pointer, both axes. Godot's
  stock bar is a light-grey capsule drawn for the editor, and on these near-black
  pages it was the one control that looked like it came from another program. The
  theme goes on the **window** as well as on each screen root, because every 2.0
  modal mounts on a CanvasLayer of its own and a CanvasLayer breaks the Control
  chain a theme travels down — which is why the modals were the ones still coming
  up grey.

  **A modal opens in the middle of the screen and stays there.** `ModalScaffold`
  centred the panel once, at build time, while it was still an empty shell with a
  width and no height — so the panel's *top* landed on the middle of the page and
  everything it then grew hung below that. The relic you just found opened against
  the bottom edge with its art off it. The panel now re-centres whenever it
  resizes *or* its content settles, and a panel built content-sized shrinks back
  to its content: a label reports an enormous minimum height until it has wrapped,
  and a Control on a non-container parent only ever grows to its minimum, never
  back. `BossNoticeModal` had hand-rolled half of this; it is one implementation
  now, and `ItemDropModal` — which had none of it — is the one that was visibly
  wrong.

  **The whole checklist row lights its enemy, not the two pixels of padding around
  the tick-box.** Godot hands `mouse_entered` to the one control under the cursor
  and not to its ancestors, so a row bound only on its frame reported nothing
  while the pointer was on the CheckBox — which is most of the row's width — or on
  the Notes button. Every descendant carries the binding now, and leaving is
  positional: crossing from the box to the button is one row, not a departure and
  an arrival.

  **The Boss Incoming popup's portraits open.** It names three bosses it is
  warning you about and had nothing to say about any of them; clicking one now
  opens the same card the battlefield opens — goal, damage, tier — over the popup,
  read-only, since no body exists to push or bomb yet.

  **A conjured enemy comes from the run's own difficulty.** A curse's bill and the
  Scroll of Create Monster roll through `roll_conjured_enemy` rather than
  `roll_enemy`: the offering's roll widens a thin bucket all the way out to "any
  enemy authored", which is right when a game must always get one and wrong for a
  body that is priced on nothing but the tier it came from. It may only step
  *down* to the nearest stocked tier — nothing is authored at Insane yet — and
  never up.

  **Curse of the Bell now bites when you forget.** Its condition reads *"you don't
  ring a bell"* rather than *"ring a bell"*: the other two curses in the roster are
  things you must avoid, and this is the one that is a thing you must remember,
  every game, forever. No code knows which way a curse points — the row composes
  from the Condition either way — so the inversion is a sentence in the sheet.

  **And the Relic Trader wants five relics before he shows up** (`relics >= 5`, a
  new Requirement stat). He lays out three offers, each spending one of yours
  against one you don't have, so a pack of one or two was a shelf with gaps in it.
  The five are five he would actually *take*: `relics` counts rollable relics
  only, since Starter, Boss and Event relics are excluded from a swap in both
  directions and counting them would let the gate pass on a pack he wouldn't
  touch.

- **The Relic Trader is three offers and one line.**

  The **Trade Nothing** button is gone. It was a fourth choice that existed to
  say what an empty list already says: a run he wants nothing from is shown no
  offers at all, and `EventModal2` answers a modal with no available choices with
  its own **Leave**. Keeping the decline made every *other* visit a four-button
  event whose fourth button was "no".

  And he says the same thing whichever row you point at — *"Hehehe Heh... Thank
  you!"* — instead of three sentences narrating a swap the button just named in
  full. `<give>` / `<get>` still work in result prose; this event simply spends
  them where the player needs them, on the offer rather than after it.

- **Boss relics, two Slay the Spire events, and every curse now costs an enemy.**

  The sheet arrived with four new relics, a new curse, a new game and two pieces
  of event art, and nothing behind any of them. This is what went behind them —
  plus one rule change that touched every curse in the roster.

  **A relic's Rating can now say where it came from, not just how rare it is.**
  `items2.0` had `Starter` as a special value already: a character's opening
  loadout, excluded from every random pool. **Boss** and **Event** join it as the
  same shape of thing — a flag beside the rarity rather than a fifth and sixth
  rung on it, because `ItemData.Rarity` and `Data.RarityStep` are the same four
  rungs with no holes and a shop's price is *base + the rung* (§14). A value
  nothing can ever roll would have put a hole in two ladders and a price list to
  express something that is not a rarity at all. `ItemData.is_rollable()` is now
  the single test every random draw makes, so drops, chests, shop shelves and the
  new Relic Trader are all excluded from the three classes by one rule instead of
  three remembered ones — and each class gets its own colour and its own word on
  the card, since a Boss relic drawn in Common grey is a lie every screen would
  then repeat.

  **Beating a boss drops a Boss relic.** Not a better roll on the ordinary table —
  a relic out of a pool nothing else can reach, with no rarity roll at all, since
  "which rarity did the boss roll" is not a question with an answer. Three of them
  are authored: **Sacred Bark** doubles every loot consumable; **Calling Bell**
  pays one Common, one Uncommon and one Rare and saddles you with a permanent
  curse; **Lord's Parasol** empties the next shop you walk into, free. The
  fallback if no Boss relic is authored is the ordinary roll, because a boss that
  drops nothing reads as a bug rather than as a thin catalogue.

  Sacred Bark doubles the **bad** scrolls too, and that is the point of it: a
  version that only doubled the upside would make reading an unidentified scroll a
  strictly better gamble than it is, which is the one thing the identification
  minigame cannot afford. The multiplier lands on named fields per effect rather
  than on every integer in the dict — a Teleportation scroll's `spread` is how far
  the landing may *vary*, and doubling that is not twice the scroll, it is a worse
  one.

  **Every curse now spawns an enemy instead of charging Health.** A curse used to
  cost `lose_hp 2`, which put it in competition with the enemy stack for the same
  resource and made "take the curse" a piece of arithmetic — two damage against
  whatever the reward was worth. `spawn_enemy` bills in the run's own currency
  instead: a body that has to be *beaten*, that follows you until it is, and whose
  cost depends on where the board already is rather than on a number. It is also
  the only penalty that gets worse the deeper the run goes, since the conjured
  enemy rolls at the current difficulty. A test asserts it across the whole roster
  rather than the two rows a test happens to name.

  Curse of the Bell needed one more thing: a curse that **never expires**. The
  `Timer` column takes `N/A` for it, which is a 0 on the resource and a -1 window
  on the run — a *blank* cell is still the three-game default, because "nobody
  filled this in" and "this is forever" must not be the same value.

  **Golden Idol** (Slay the Spire) is the first event whose price is a fraction of
  the player rather than a number: 25% of Max Health to outrun the boulder, 8% of
  it to hide, the Injury curse to smash it. The percentages are the source's and
  port directly — a percentage does not care that Health here is 5–10 rather than
  75 — but *printing* them does not, so an `{expr}` hole may now name the run
  (`MAX_HP` / `HP` / `GOLD` / `GAMES`) and the button says **-3 Health** instead of
  making the player do arithmetic at the moment they are choosing. Both costs floor
  at 1: 8% of 10 Health rounds to nothing, and a Hide that costs nothing is the
  obviously correct answer to a decision that is supposed to be hard.

  It is staged the way Abyssal Baths is — **Take** is `Stay` and the three escapes
  are gated behind it, while **Leave** is gated the other way, because once the
  corridor is full of rolling stone there is no such thing as walking out. That is
  five buttons, one more than the sheet had; the events tab now carries six
  `Choice N` groups, and a blank `Choice N` still ends the list, so every existing
  event is untouched.

  **Relic Trader** (Slay the Spire 2) is the first event whose choices are not the
  same choices twice: three offers, each pairing one relic you are carrying
  against one you are not. Placement is hashed so a card's badge cannot change
  under the player; a trade cannot be, because it depends on the pack rather than
  the node — so the offers are rolled once as the modal opens and held for as long
  as it is up. A run carrying one relic is shown **one** row, not three buttons
  that swap nothing.

  The whole event still lives in the spreadsheet. `<give>` and `<get>` are name
  holes the way `{...}` are arithmetic holes, and they work in the button label,
  the result prose and the mechanical line alike — the only thing GDScript knows
  about the Relic Trader is what those two mean. Neither half of a swap may be a
  Starter, Boss or Event relic, in either direction: a starter is the character you
  picked, a Boss relic is a boss you beat, an Event relic is an event you walked
  into, and none of them is a thing to find in a stranger's coat.

  **And the sheet caught up again** — one game (*Overworld*) and its NetHack edge,
  846 games / 1205 connections, sky re-baked.

---

- **Max Health now arrives full, and the sheet's newest upload is ported: 10
  games, 13 connections, 3 events, and a way out of the game.**

  Four changes that happened to land together, each small on its own.

  **The spreadsheet caught up.** `tools/Roguelikes.xlsx` had been uploaded twice
  without a regeneration behind it, so `data/` was ten games and thirteen
  connections behind the sheet it is generated from. `import-games-godot.py` +
  `bake_atlas.py` bring it to 845 games / 1204 connections, and
  `check_map_sync.py` agrees. Three new events came with it — **Jungle Maze
  Adventure**, **Morphic Grove** and **Whispering Hollow** — and they needed no
  new columns, which is the first time a batch of events hasn't.

  **`+N Max Health` means what it says everywhere else.** It used to raise the
  cap and leave the new room empty, which is defensible in the abstract (Max
  Health and Health are different resources) and wrong in practice: every game
  this project is a graph *of* hands you a full container. So `gain_max_hp N`
  now heals by what it raises — by what actually *landed*, so Handcuffs' cap
  can't be healed around — and the one item that genuinely meant an empty
  container, **Hollow Heart**, says so with a token of its own,
  `gain_empty_max_hp`. Lunch and Mango lose the second clause they used to need
  (`gain_max_hp 2; gain_hp 2` would now heal twice); Alien Baby heals along with
  the rest.

  **Losing Max Health is deliberately not the mirror of gaining it.** The cost
  takes the room and leaves the Health — 20/30 losing 5 is 20/25, and only a
  player who was already at full loses anything at all, because there is nowhere
  for the overflow to go. Emptying the container on top of the price the event
  already charged is two punishments for one choice, and Unrest Site charges
  enough as it is.

  **`lose_gold all`** joins the reward DSL as the one amount the sheet cannot
  write as a number: what it charges is settled when the choice is taken, not
  when the `.tres` is written, which is what lets Morphic Grove's Morphics be
  the same trade whether you walked in with 3 gold or 30. Gold only — `lose_hp
  all` is a death with extra steps.

  **And there is now a way to leave.** Neither menu had one: the only exits were
  the window's close button and the process. The main menu gets an **Exit Game**
  button that quits on the press (nothing is live there, saves are on disk, and
  a confirmation between the player and the door is pure friction), while the
  in-run `☰ Menu` gets an **Exit game** entry that asks first — offering **Save
  & exit** beside Exit and Cancel, since the open question is whether this run
  goes in the save list, not whether you meant to press the button. Save & exit
  quits only once a save has actually been written, so a blank name leaves you
  where you were.

- **The Abyssal Baths finally say something when you linger, and `Result` became
  a ladder to let them.**

  Linger and Exit Baths shipped with empty `Result` cells — the text could not be
  sourced at the time, and an invention presented as quotation was the one thing
  worse than a gap. So the one button in the game a player presses over and over
  answered with silence, and the way out of the water closed the modal without a
  word.

  Filling Linger's cell is what turned `Result` into a **ladder**. Slay the Spire
  2 does not repeat one line at you; it answers each dip with a hotter one and
  finishes on a warning:

  ```
  press 1   The temperature keeps rising! How long can you endure…
  press 2   It keeps getting hotter! The pool's bubbling sounds like laughter…
  press 3   …you have lost track of time and your mind... It's nice in here.
  press 4+  If you bathe any longer you will die.
  ```

  A `Result` cell is now `||`-separated rungs, **one per press, the last standing
  for every press after it**. That last part is what makes an unbounded ladder
  authorable at all: Linger's cost climbs forever, so its prose cannot enumerate
  forever, and a death warning that keeps warning while the player keeps pressing
  is the right behaviour rather than a fallback. It is the prose half of `{X}` —
  the numbers already escalated from one authored group (`{4+X}`), and now the
  voice escalates with them, still from one group and still one row of the sheet.

  A cell with no `||` in it is a one-rung ladder, so no event authored before this
  changed shape. More than one rung only means anything under `Repeat: Again` —
  `End` closes the event and `Stay` spends the choice — and the generator rejects
  the combination rather than letting unreachable prose rot in the sheet.

  **The five new strings are lower-confidence than the rest of the event.** Prompt,
  Immerse and Abstain are the game's own, read off the source; these were
  reconstructed from search-engine summaries because every site carrying them is
  blocked from the environment they were authored in. The order of the first two
  rungs is the least certain part. `docs/event-sheet-authoring.md` §7 says so where
  an author will see it, and correcting it is one cell and a regeneration.

- **An Events tab in the dev panel, and one statement of why an event turns up.**

  The panel's fifth tab lists every authored event with a **Start** button, but
  the button is the smaller half. The other column is the reason each event is or
  is not standing where you are:

  ```
  Scrap Ooze    (3 choices)    ✓ eligible here
  Unrest Site   (2 choices)    ✗ not a dead end, needs Health <= 70%
  Punch Off     (2 choices)    ✗ used 1/1 this run
  ```

  That is the part worth building. Placement is **hashed** from the node id and
  the run seed rather than rolled, so a card's `✦ EVENT` badge can never change
  under the player — and the same property means an author cannot reload their way
  into a new event, and an event that never appears says nothing about which of
  the five gates stopped it. Now every gate names itself. **Clear fired counts**
  and **Re-roll placement** sit above the list, because `Limit 1` is on every
  authored event and the second look at one is otherwise blocked by a counter.

  **The blockers and the roller are the same code.** `EventSystem.blockers_for`
  is the single statement of the gates and `_eligible_for` is now
  `blockers_for(...).is_empty()`, so the list an author reads cannot drift from
  the rule the game applies — a test asserts the two agree. `requirement_text`
  moved there too, out of `Collection`, and learned that the gate stats have
  names: `Hp <= 70%` reads `Health <= 70%` on the event's Collection page now as
  well as in the panel.

  **Starting one goes through `Overworld2.open_event`**, which queues it down the
  ordinary path rather than raising an `EventModal2` of its own — so a started
  event has the same finished handler, the same refresh and autosave, and a
  `play_game` choice really does post the run off to a tagged game. It refuses
  when a modal is already open, when the run is over, and — the one that matters —
  when an event is already **queued**, since overwriting that would eat the event
  the player actually walked to a dead end for.

  Also: the Collection stopped telling events they "fire on arrival". `Trigger:
  Before` is inert (§13), so that line was describing a spreadsheet cell rather
  than the build.

---

- **Two new games, and an event that rolls dice at you.**

  **The sheet's new games and connections are ported.** `Gordian Quest` (2020)
  and `Montabi` (2026) join `data/games/`, both with cover art, taking the map to
  **835 games and 1191 connections**. Four new edges came with them — Slay the
  Spire into Gordian Quest and Dice & Fold, Aethermancer and PokéRogue into Montabi
  — and `check_map_sync.py` now reads clean against the redrawn `Roguelikes.drawio`:
  every node matched by name, every Y position agreeing with its Year, and the
  only two entries left in the drift report are the pre-existing pair (the
  backward `Rogue → Beneath Apple Manor` line drawn on the map, and
  `Diablo → Escape The Mad Empire` recorded in the sheet but never drawn).

  **The Manager's level-up pays the gold it says it does.** Their `Reward` cell
  had grown "and +1 Gold" in the sheet, and the character generator dropped it on
  the floor: gold is not one of the run verbs `REWARD_VERBS` knows, so the token
  parsed to nothing and the level-up quietly paid only the Push. It parses now,
  and `GameState.apply_level_up_stats` gives it a branch of its own rather than a
  row in `_LEVEL_UP_ABILITY_FIELDS` — that loop writes its field with `set()`, and
  gold has to go through `change_gold` or the purse on screen never hears about it.

  **Scrap Ooze, and the `chance` token it needed.** The fifth authored event, and
  the first from the original Slay the Spire rather than Slay the Spire 2 — all
  four of its strings are the game's own, verbatim. Every event before it was
  settled the moment you pressed the button; you could be charged, gated, sent
  somewhere or handed an objective, but you always knew what the press bought.
  Scrap Ooze is nothing *but* the not-knowing, so it could not be authored at all
  until the Effect DSL learned to gamble:

  ```
  Reach Inside   Stay    lose_hp 1;      chance 25% -> gain_chest small 1
  Deeper         Again   lose_hp {2+X};  chance {35+10*X}% -> gain_chest small 1
  Leave          End     nothing
  ```

  Two column groups for one hand in the ooze, because that is the game's own
  button — Slay the Spire renames `[Reach Inside]` to `[Deeper]` after the first
  grab, which is exactly the staging `Repeat: Stay` already did for Immerse →
  Linger in the Baths. **The damage is this game's and the odds are the
  original's:** Slay the Spire opens at 3 HP against a 75 HP pool, and Health here
  is 5–10 — where 3 is a third to over half a character for a 25% shot — so, as
  asked for, the ladder starts at **1 and climbs by one per failed reach**. The
  25%, +10-per-failure odds are untouched, so a player who keeps reaching until it
  lands pays about 6 Health over about 2.7 reaches: more than a whole character at
  the low end, which is why the event belongs at a dead end you had to choose to
  walk toward. A relic is a Small chest — one item offered, so it reads as the
  random relic the original hands over rather than as a pick.

  **`chance` is an arrow verb, and a won roll closes the event.** `Again`
  describes what happens when you *lose*; there is nothing left to reach for once
  the relic is in your hand. Its percentage is an ordinary reward amount, so a
  `{expr}` hole climbs it exactly as one climbs a cost, and it is clamped to a real
  percentage so an unbounded ladder becomes a certainty instead of running past
  100. The prose comes from two new event-level columns, **`Chance Won` /
  `Chance Lost`** — the same argument `Goal Met` / `Goal Missed` already made,
  since an outcome decided by the roll belongs to the event's voice and not to
  the button that produced it, and both reaches print the same two lines.
  Alongside it, "must be the last clause" stopped being a rule written twice:
  `add_goal`, `play_game` and `chance` share one check now, and that single rule
  is also what keeps a cell to one arrow verb — a second could only appear after
  the first, which being last forbids.

  **The curses were already portable** — `curses2.0` has been a tab in
  `Roguelikes.xlsx` since the events sheet landed, and `generate_curse2_tres.py`
  regenerates both curses from it byte-identically. Nothing to do there.

  **And the README now has [Authoring an event](README.md#authoring-an-event)** —
  the how-to that `docs/event-sheet-authoring.md` never was, since that document
  argues for the format rather than explaining how to fill it in. Columns, the
  whole `Effect` token vocabulary, `Repeat` + `{X}`, art naming, how to reach a
  new event in a running game, and the exchange rate a dead-end event has to pay.
  Writing it turned up two things the sheet says but the build does not do, both
  now flagged where an author would hit them: **`Trigger: Before` is inert** (it
  parses, generates and is described in the Collection, and nothing reads it —
  every event fires after the game is beaten), and **a `needs <resource>` gate
  only checks, it does not deduct** — the design doc's "spend a key, take an item"
  was never true, and a choice that should cost the key has to write the charge
  itself. Every token in the new guide was run through the parser rather than
  transcribed from memory, which is what caught them.

---

- **Seven from playing it: the enemy on the board, the shop on the page.**

  **The enemy of the game you are playing now stands on the battlefield.** It
  used to wait in the off-field lane with a NOW PLAYING tag and walk onto the
  grid only once its game was reported — which is where the "one-game grace"
  came from. The grace is now a DISTANCE rather than a rule: the enemy spawns on
  the back column the moment you pick its game and closes in from there, taking
  its turns with every other body. Meeting its goal still defeats it before it
  acts at all, because goals met this game land their hits before the turns run;
  missing it means you have already watched it take a step. `GameLoop2.current`
  and that body's stack entry are now literally the same Dictionary, so there is
  exactly one record of its health, its statuses and its square — and every
  removal goes through one door (`_take_off_board`), because a body bombed out
  from under the report step used to be able to leave `has_current()` answering
  for an enemy that was not there.

  **The shop moved out of a modal and onto the page, under the board.** The run's
  rhythm is report the game → see what it cost you on the board → choose where to
  go next, and a full-screen shop dropped into the middle of that stopped
  everything to ask a question the player had not asked yet — while covering the
  two things the answer depends on. `ShopPanel2` mounts under the battlefield,
  blocks nothing, and stays for the whole visit: travelling on is what closes it,
  which is what walking out of a shop has always meant. It has no Leave button
  for the same reason. Because it can sit below the fold, a **`🛒 Shop ↓`**
  pointer floats at the foot of the screen until the panel is scrolled to.

  **The checklist and the board point at each other.** A goal on the list and a
  body on the field are the same fact written twice, and nothing said which line
  went with which enemy — four goals beside four bodies left the player matching
  them up by name. Hovering a goal row now lights the body it belongs to;
  hovering a body lights its row. One binding, both directions.

  **A boss round is a popup, not a strip.** "⚠ BOSS INCOMING" was a banner above
  the offering: it shoved the offering, the checklist and the board down the page
  at the moment they were being read, and then held a row of a one-screen layout
  for the whole round. It is `BossNoticeModal` now, opened once per round, with
  room for the part the strip never had space to say — a boss round is a
  different set of rules, not just a harder game — and the portraits of the
  bosses on the table.

  **A detour hands over no event of its own.** An event that posts the run off to
  another game (`play_game`, §10) had that game fire the event standing at ITS
  node on the way back, so beating the mecha game Punch Off sends you to gave you
  the stay-or-return question AND a second event dropped on top of it. A detour's
  destination is somewhere the run was *sent*, not somewhere it *routed to*, and
  nothing is waiting there. The detour's own far side is queued behind the
  resolve now, on the same path the event and the shop take, rather than being
  raised over an animation that is still playing.

  **…and that stay-or-return question is asked with the offering.** It was a
  ConfirmationDialog with two game names in a sentence, on the grounds that the
  interesting decision was taking the detour. That was wrong: it is the biggest
  routing decision the detour creates, and the run shows you a map for every
  ordinary step. It is now two cover cards on the offering, each opening the same
  `GameChoiceModal` every other card does — the route from there drawn as the
  real ladder, the shop and event flags, your record in the game — with the
  Travel button relabelled to what it actually does. The card drops the enemy
  block and the tries line, because no enemy is rolled and no game is being
  committed to: this question moves the run, it does not start a game.

  **Two things are no longer drawn over an enemy's picture.** The grid outline
  that was re-drawn on top of the art (so a sprite filling its square still
  showed a border) ruled a line across every body, and the boss skull and the
  "in 2" walking counter sat across the head of the art — on a 7×7 board's 46px
  cells, over most of what identifies the enemy. Both are gone. Nothing is lost:
  a boss is already drawn in the boss's own orange and carries its portrait
  beside its name on the checklist, and the walking still owed is the first line
  of the body's own hover.

---

- **Gold, and a shop at every hub on the map.**

  **A defeated enemy pays 1 gold, a boss 3, and that is the whole faucet.** The
  numbers are deliberately a tenth of the combat build's — gold used to start at
  99 and the Challenge Rift paid 50, at which scale a price is a rounding error
  and every purchase is automatic. A run is 6–12 games, so clearing most of your
  goals earns 8–15 gold against prices of 3–6: **two to four purchases in a whole
  run**, each of them a decision. It also keeps every figure on the HUD to one
  digit, which the OBS companion window (§9) is going to need.

  Gold **rides the drop, not the corpse** — it is paid inside the branch of
  `GameLoop2._defeat` that grants the item, which gets three rules for free. The
  current game's enemy pays. A follower whose old goal you fulfilled five games
  late pays exactly the same, because the goal was the price either way and
  taxing a slow solve would argue against the stack the whole run is built on.
  And a **bombed** enemy pays nothing: a bomb already drops no item, it is an
  escape from a goal you couldn't do, and letting it mint currency would make
  bombing the cheapest way to farm the shops.

  **Shops stand at the ten best-connected games on the map** — Slay the Spire,
  Vampire Survivors, Isaac, Hades, Balatro, Spelunky Classic, FTL, NetHack, Dead
  Cells, Enter the Gungeon on the full catalog, and whatever the ten biggest are
  on an OWNED run, since hubs are measured after the filter like every other
  degree question. The degree curve has a real shoulder at ten: the eleventh game
  down is in the low twenties with a long flat tail behind it.

  **This is a second routing axis, and it is the opposite shape to events.** An
  event hangs off a dead end — a two-game round trip for one game's reward, which
  is why it needs a badge to be worth taking at all. A hub is the *middle* of the
  map, rarely far off the road, so "swing through the big node" is cheap and
  repeatable. Until now every step was measured against one question, which was
  whether it took you closer to the Amulet. This is the second one.

  **The shelf is three items and it stays.** Stock rolls once and persists for the
  whole run; buying marks a slot sold rather than removing it. So a hub you
  cleared out is a hub you know is empty, and a hub you left two items at is a
  reason to come back — which is the point, and why **opening that game's card
  later lists what is still on its shelf and what it costs**. A shop you have
  never visited says only that one is there: the stock is what the first visit is
  for, and drawing a card must never decide what is in a shop you haven't walked
  into. Rerolling costs **1 Scramble**, not gold, because a shelf of three things
  you don't want is the same problem as an offering of three games you don't want
  and deserves the same answer — and pricing it in gold would let a rich player
  grind the whole 21-item catalog at one hub.

  **Every character now starts with 3 gold**, from a new `Gold` column on
  `characters2.0`. Three is exactly one Common item, so the first shop a run
  reaches is always worth walking into. It sits between `Health` and `Bash`
  rather than inside the verb block, because `Bash`..`Keys` is a contiguous range
  that both the generator and `GameState.START_RANDOM_POOL` walk. Gold does not
  carry between runs.

  **`Epic` is gone from `ItemData.Rarity`.** Nothing ever rolled it and nothing
  was ever authored at it — it existed only to make `ItemData.Rarity` and
  `Data.RarityStep` disagree about what the number 3 meant, which cost a
  translation function every time a rarity was rolled. Shop prices are "3 gold
  plus the rung", which is the third thing that wanted the ladder to have no
  holes in it. The two enums are now identical, `roll_item_rarity` is a
  pass-through, and one 2.0 item and two legacy ones moved from rarity 4 to 3.

- **Reaching the Amulet is the win, and three fixes around it.**

  **Beating the Amulet game wins the run — the goal box is a bonus.** It used to
  require BOTH: the Amulet game reported AND the goal-enemy standing there
  satisfied. So a player who walked the whole road, got to the Amulet game and
  beat it, but hadn't happened to "destroy an enemy spawner" on the way through,
  watched the run carry on as though nothing had happened. The entire run is a
  search for one game; arriving and playing it is the answer, and the enemy's
  goal is a bonus on top rather than the lock on the door. The report step says
  so now — the row reads "🏆 Amulet goal (bonus)" with a line under it — and the
  win is recorded against that game either way.

  **The health badge is no longer buried by the damage badge.** ❤ and ⚔ were
  anchored to opposite bottom corners of a body, so each grew from its own corner
  inwards — and the moment an enemy got a second swing, "⚔3×2" grew left and
  printed itself straight over the ❤. It bit exactly when it mattered most:
  multi-swing means the Amulet is close, which means the board is at its widest
  and its cells at their smallest (46px at 7×7), so the damage badge was at its
  longest over the least room. They share one row now — health left, damage
  right, a spacer between — which is identical to the old corners whenever both
  fit and simply cannot overlap when they don't. The badge also lost its space
  ("⚔3×2", not "⚔3 x2"), which is a whole character of width back.

  **A pickup repaints everything, not just the pack.** An item's payload lands on
  the run the instant it is taken — passive stat bonuses folded in, item_acquired
  effects already fired, a shield already spendable, a Mine-r Construction having
  already grown the board — but the handler relisted the pack and repainted the
  chip row only. The shield pips, the battlefield summary and the board itself
  went on quoting pre-pickup numbers until the next report refreshed them. The
  board is the one thing that waits: a repaint frees the bodies a resolve
  animation is mid-slide on, so a pickup during the playback defers its repaint
  to the end of it rather than wiping the animation it landed in.

  **Confirmed: escaping fires no "after game beaten" trigger.** It already
  didn't — everything hanging off finishing a game (the item hook, the Harvesting
  gold payout, the recharge tick charged actives live on) comes through
  TriggerBus.game_beaten, which sits inside the not-escaped branch. Now pinned by
  tests, in both directions: an escape fires none of it, a game played to a
  verdict fires it even when the goal was missed.

---

- **Four more from playing it, and one crash.**

  **Escape is open from the first second on a game you have played before.** The
  way out of a game you can't beat was gated behind five lost runs, which is the
  right price for a game you have never got through — the alternative is a player
  who quits the run instead — and exactly the wrong one for a game you have
  already cleared. There is nothing left to prove there, so being made to lose at
  it five more times to unlock the door is a tax on the least interesting thing
  in the run. `can_escape` now has two doors: the lost-runs rule for a game with
  no record, and immediately for one with. The tooltip says which is holding it
  open.

  It is the same escape either way — only the gate moved. The goal-enemy still
  walks onto the board, everything already out there still takes its turns, and
  the game still isn't credited (no drop, no event, no beat).

  **And BEATEN now means WON.** The escape reads the run's own beaten list, and
  that list was a lie: any report that wasn't an escape banked the game, a missed
  goal included. So "⚔ Beaten 11 times" counted visits, `has_beaten_game` meant
  "been here", and a game you had FAILED paid the repeat-beat Dash for failing it
  a second time. Every one of those reads as a claim about winning, in the UI and
  in the code, so all of them now require the goal to have actually been met —
  the run's list and count, the lifetime tally the Collection and tier list
  print, the amulet win, and the Dash.

  The escape's door is the RUN's list, not the lifetime one: a win in some run
  last week is not a fact about this one — different character, different board,
  and the shields have to be spent again either way. What it is for is the
  repeat, the game already cleared earlier in this same run, which is the card
  the offering flags with ⚡ +1 DASH and the one it is pure grind to be held at.

  One thing deliberately left wider: `TriggerBus.game_beaten`, which paces the
  "after beating a game" items, still fires on any game FINISHED rather than won
  (an escape is the only report that doesn't fire it). Every one of those items
  is balanced around firing once per game played, so narrowing it is a balance
  decision rather than a naming fix.

  **The compendium's grid art is half the size.** Games, items, characters and
  enemies were drawing 190/100/120/116px thumbnails, which fitted three game
  covers across; the compendium's job is to let you SCAN 833 games, and a grid
  you page through four at a time is a scrolling exercise. Halved, with the cells
  and the name faces brought down to match, a row holds five. The DETAIL panel is
  untouched: that is where you look at one piece of art properly, and it is the
  reason the grid doesn't have to.

  **Events are in the compendium.** They were the one 2.0 set it didn't carry and
  the set it helps most: an event fires once, mid-run, inside a modal you answer
  under pressure, and the three options you didn't take are then gone for good.
  The new tab lists every event with its art, rarity and choice count, and the
  detail panel carries the prompt, where on the map it can appear, its tier and
  state gates, and every choice in full — effects, goals, curses, repeats and
  locks. Search reaches the option text, because that is how anyone actually
  remembers one.

  **Dev mode was full of the old game.** The Add-item list appended
  `Data.all_items()` — the 112 combat-era relics from the build this one replaced
  — on top of the 21 that ship. They are `ItemData` too, so they listed and
  granted cleanly and then sat in the pack doing nothing, because no games-first
  code honours them. The pool is `DevTools.item_pool()` now, 2.0 only, with a
  test that says so.

  **A repaint under the cursor no longer errors.** Clicking an enemy repaints the
  board, which detaches every body on it — including the one the mouse is over,
  whose `mouse_exited` Godot then fires from inside the removal loop. That
  handler restores the body's draw order, so it called `move_child` on a parent
  mid-removal: "Parent node is busy setting up children". The hover handlers now
  stand down during a repaint (and on a node that has already been detached),
  which costs nothing — the repaint rebuilds every node they would have been
  reordering.

---

- **Five UI passes, all from playing it.**

  **It opens in a window now, and that is the default.** The game shipped
  borderless-fullscreen and the reasoning still holds as far as it went — you
  alt-tab out of this game constantly, and borderless swaps instantly where
  exclusive is a mode switch — but it skipped the step before: a window that
  covers the screen also covers the taskbar you are alt-tabbing *with*. So
  `project.godot` opens `mode=0` (WINDOWED). Both fullscreens stay on the
  Settings list and F11 still toggles; leaving either one now re-fits and
  re-centres the window instead of handing back a "window" the size of the
  screen.

  The window and the canvas are two different numbers, and only the canvas is
  1280x720. That stays exactly as it was — it is the box the layout is built to
  fit, and `stretch/mode` scales it into whatever the window is — while
  `window_width/height_override` opens the WINDOW at 2560x1440, so a 1440p screen
  draws the page at 2x rather than in a corner of the desktop. The size is a
  request: `Settings.windowed_fit()` clamps it to the screen's usable rect minus
  the window frame (the title bar sits outside the size being set, so a window
  fitted to the usable rect exactly still hangs its bottom edge under the
  taskbar), floored at 1280x720 because a page shown whole under a taskbar beats
  one cropped to fit above it. It is a pure static function because a headless
  runner has no window manager, and so no decorations and no taskbar to check any
  of this against. The saved preference moved to a versioned key
  (`Settings.DISPLAY_KEY`): a `settings.cfg` written under the old default holds
  an explicit borderless value for a player who never chose one, and reading a
  new key is what tells "never chose" apart from "chose the old default" —
  exactly once, after which a real choice sticks.

  **Push is a direction now, not a distance.** It shoved a body one column back
  and that was the whole verb: a delay, priced the same wherever it was spent. It
  now moves one body one cell in **any cardinal direction**, and the grid's own
  rules give each one a different job — back buys the games it takes to close in
  again, forward hands over a free step to unjam a column, and **up/down is a
  lane change**, which is the one move an enemy can never make for itself
  (`path_blockers` is written on enemies never changing lanes). Shoving a body
  into an occupied lane parks it behind whatever is there for good; shoving it
  out of one opens the road it was blocking.

  The interaction inverted with it. It used to be select-then-verb, which meant
  the Push button spent its life disabled explaining why. Now the verb is **armed
  first and aimed second**: press `⇤ Push`, click the enemy, and an arrow appears
  on every side of that body a shove could actually land on. Nothing is spent
  until an arrow is pressed, so arming, re-aiming and cancelling are all free —
  and a direction the rules refuse is never drawn rather than drawn and refused.
  `GameLoop2.push(instance, dir)` defaults to BACK, so the enemy card's one
  button, DevTools and the headless harness all still mean what they meant.

  **The choice popup's cover got out of the way.** At 210x280 the box art ate the
  left column of `GameChoiceModal` and pushed the enemy, its goal and the statuses
  riding on it under a scrollbar — and the cover is the one thing on that popup
  you have already seen, because it is what you clicked. It is 140x187 now and
  the enemy's portrait went up to 96px on the room it gave back.

  **The map window minimises instead of closing.** Over the star chart it had a
  Close of its own, a metre from the chart's Close, and pressing it threw away
  the route ladder you had just opened — the chart's own Close already takes both
  down together. The corner button rolls the window up to its title bar and
  unrolls it again, keeping its position and its width so the bar doesn't move
  under the cursor that clicked it. Opened *without* a chart under it (the start
  picker, or an unbaked atlas) the panel is the only thing on screen, and there —
  and only there — it still keeps a Close.

  **A repeat game says so on the card.** Beating a game you have already beaten
  this run pays +1 Dash, and that was stated only inside the popup — so the one
  card on the table worth revisiting looked exactly like the ones that aren't.
  There is a `⚡ +1 DASH` line above the cover now, mounted on every card and
  blank off a repeat, so one badge doesn't knock the other covers out of line.

---

- **Five things the events pass got wrong, found by playing it.**

  **A "Small Chest" was opening two items.** `gain_chest` carried the chest's
  SIZE as `choices` — small 1, medium 2, large 3, huge 5 — and the handler
  dropped it on the way to `grant_chest`, so every sized chest fell through to
  the reward screen's own default (`BASE_ITEM_CHOICES` plus Discovery). The size
  reaches the screen now, which also means the Battleworn Dummy's ladder is real:
  Setting 2 pays one item, Setting 3 pays three.

  **Two chests are one screen with two chests on it.** They used to open two
  screens back to back, which reads as a single screen flickering — you cannot
  weigh the second chest's offer against what you just took from the first, and
  nothing marks it as a different chest at all. `RewardScreen.setup_chests()`
  takes every banked chest at once and gives each a labelled group with its own
  roll and its own pick, so "+2 Small Chests" is visibly two chests of one item
  rather than one chest of two. A chest you have answered collapses to a ✓ and
  the screen waits for the rest.

  **An event goal is on the checklist the moment you take it.** Events fire when
  a game is beaten, so the goal lands while the player is still looking at the
  OFFERING — but the choosing-phase checklist only listed enemy goals, statuses
  and the level-up. Taking on "beat a game in 1 attempt" and then being shown
  nothing about it until after picking the next game is exactly backwards, since
  the goal is the thing that should inform that pick. Event goals and curses are
  read-only rows there now, countdowns included.

  **Enemies whose art fills the square have their border back.** The footprint
  tiles carry the threat colour, the selection ring and the hover cue, and they
  were drawn UNDER the art — fine for a sprite with space around it, invisible
  for one drawn edge to edge like the Wisp. There is a second, transparent,
  border-only tile over the art now, so a full-square enemy shows the same
  outline as every other and its threat colour is legible again.

  **Health is in the top-left corner and never moves.** It lived on the
  battlefield beside the hero, which meant the one number that ends the run was
  covered whenever anything mounted over the board — a chest, an event, a reward
  screen. It is a header chip now, repainted from the same `_refresh_stats` every
  `hp_changed` already routes through, and it goes white-hot under a quarter. The
  title gave up the left edge for it and took the centre.

  **And an event can be put away.** Beating a game that both drops a chest and
  fires an event used to stack three things on one screen while the board was
  still animating underneath them. The event modal has a **Hide** button (and
  Escape now hides rather than doing nothing): the panel and its click-blocker go,
  a "✦ *event* — resume" chip sits in the bottom-right corner — clear of the Menu
  button and the toasts — and nothing about the event resolves until it is
  brought back. Watch the board, take the chest, then answer the event.

- **Events are built.** The sheet had a format and four authored events and
  nothing that read them; now the run does. `CurseData2` / `EventData2` plus two
  generators turn `curses2.0` and `events2.0` into `data/`, a new `EventSystem`
  autoload owns placement and resolution, `EventModal2` is the screen it happens
  on, and `Overworld2` grew a badge and two checklist sections. 22 tests in
  `test/test_events2.gd`; the suite is 745 tests, 743 passing, 2 risky (the two
  documented early-returning graph tests).

  **The reward-token DSL still has exactly one implementation.**
  `generate_status_tres.py` owns it and the two new generators import it rather
  than learning `gain_chest small 1` a second and third way. It grew the cost
  half of its vocabulary for this (`lose_hp`, `lose_max_hp`, `lose_stat`,
  `lose_gold`, `heal_full`, `gain_loot`, `apply_status`, `obtain_item`,
  `nothing`) and every existing status regenerated byte-identical.

  **Placement is hashed, not rolled**, and that is the load-bearing decision in
  the whole feature. A card's badge is a promise about what is waiting at that
  node, and the offering is redrawn constantly — a bash refilling a slot, a
  scramble, an arrival. Roll the event when the card is drawn and the badge lies
  the moment anything redraws. So `EventSystem.event_for(node)` hashes the node
  id against a new `GameState.run_seed` (saved with the run, so it survives a
  reload and not just a redraw), exactly the way `_slot_enemies` keyed off
  `_offer_seed()` already pins the enemy behind a card.

  **The badge shares the Amulet's row.** `_make_choice_card` already mounts a
  fixed-height label above every cover, blank off the Amulet, so the covers stay
  in line — `✦ EVENT` goes there in accent orange, and the Amulet wins the row
  when a card is both, because winning the run outranks a bonus. The choice
  popup names the event, since that is where the routing decision actually gets
  made (§4.2).

  **Only a beaten game earns its event.** Escaping forfeits it and leaves it
  standing for a later visit, which keeps it a reward rather than a toll for
  arriving. The modal opens from `_end_resolve`, after the board has finished
  playing the resolve back, so it never lands on a moving battlefield.

  **The checklist now carries three kinds of row and three colours** — enemy
  goals green, event goals accent, curses purple (`UITheme.CURSE`, new). Both of
  the new kinds show their countdown, because an objective with a clock on it is
  a different decision on its last game than on its first and the player can see
  that clock nowhere else. A claimed event goal retires; a triggered curse does
  **not** — only its timer clears it, which is the entire difference between a
  bonus and a bill, and the one thing a test would have caught if it drifted.

  **`play_game` moves the player and nothing else does.** It picks a tagged game,
  runs it as an ordinary game — enemy and all — without counting as a route step,
  pays the `->` payload when it is beaten, then offers stay-or-return, with
  "stay" only when the game is really on the run graph (standing on a node with
  no edges is a dead run). When no game carries the tag it pays out anyway rather
  than swallowing a choice the player already made in good faith.

  One tool fix fell out: `_xlsx_surgery.write_grid` matched only the paired
  `<sheetData>` form, and a sheet that has never held a row writes it
  self-closing, so the first write to `curses2.0` would have resized the
  dimension and written nothing. It matches both now and raises if it finds
  neither.

  **The modal sizes itself to its content.** Two columns when there is art — the
  picture on the left, the words and the buttons on the right — because a
  full-height illustration plus the Abyssal Baths prompt plus four choices with a
  mechanical line each ran off the bottom of a 720p viewport in a single stack.
  Side by side, the art costs no vertical room; the panel then fits whatever is
  in it and only starts scrolling once that would overflow the window, art
  staying put beside the scrolling column. A two-option event is a small card, a
  nine-option one is a full-height panel with a scrollbar, and neither is padded
  out to the other's shape.

  One Godot trap on the way: centring a panel by writing `position` stores it as
  an offset from `anchor × parent_size`, and this modal's parent is a Control in
  a CanvasLayer that has no size yet when the fit pass first runs. With a
  zero-size parent the panel rendered half off the top-left corner. Writing the
  offsets directly is absolute and lands the same whenever it runs.

  **An event that sends you to a tag is not staged unless the tag has games.**
  Punch Off's whole bargain is "do the work and take everything" against "take
  the treasure and wear the Injury" — with no mecha game to go and play, the work
  option is a dead button. The pool is now checked before the event is placed,
  which is before the badge is drawn, so the badge stays honest. It also fixed a
  real bug: the destination roll used to sweep the whole catalog and ignore the
  run's game filter, so an OWNED run could be sent off to a game the player does
  not own. Gate and roll now read the *same* list — if those two disagreed, an
  event could advertise a detour it cannot deliver — and the rule is derived from
  the event's own content, so a future `play_game tag=<anything>` is covered
  without anyone remembering to ask.

  `docs/event-sheet-authoring.md` §12 is the map of what runs where.

- **Events have a home, and it is the dead ends.** Almost half the map is a leaf:
  330 of the 833 games have exactly one connection, and another 199 have two.
  Visiting a leaf is a **round trip** — a game in, a game back out the way you
  came — for one game's reward, and every card already quotes that cost to the
  player as a route badge. The hub rule (`HUB_CONNECTIONS`) fixed the *routing*
  half of this years ago by guaranteeing a way onward from a big node; nothing
  ever made the small node worth entering.

  So an **event fires after the game at a dead end is beaten**, on top of the
  normal drop. That one placement rule answers both of the questions that had
  been keeping events shelved — where they go, and why anyone routes into a
  corner — and it sets the exchange rate: a dead-end event should pay about one
  game's reward, because one extra game is exactly what the detour costs.

  The `events2.0` sheet is **one row per event**, like every other `*2.0` sheet,
  with the choices in numbered column groups — `Choice 1 | Repeat 1 | Result 1 |
  Effect 1`, then the same four for 2, 3 and 4. Twenty-eight columns. The reason
  the choices are *columns* rather than one packed `Choices` cell is that an
  event is mostly prose, and prose needs a cell of its own to be editable at all.
  That is how the old `events` sheet failed — catalogue metadata in the sheet,
  and every choice, outcome and effect hard-coded in an `AUTHORED` dict inside
  `generate_event_tres.py`, so the sheet could not hold the part of an event that
  *is* the event. Numbered groups keep every string in its own cell *and* keep
  the sheet sortable and filterable like the others.

  `Effect` is the **`statuses2.0` reward-token DSL, reused unchanged**, so a
  chest an event pays is the chest an item pays. `{X}` holes come with it — and
  inside an event **X is the number of times this choice has already been
  taken**, which together with the new `Repeat` column is the whole
  push-your-luck grammar. One authored group escalates on its own instead of four
  near-identical groups drifting apart the moment someone tunes them.

  **Abyssal Baths** (Slay the Spire 2, the Underdocks) is authored as the first
  event, in the game's own words — prompt and outcome text verbatim — because it
  is two-stage and exercises every column. `Immerse` is `Stay`: it keeps the
  event open but takes *itself* off the table, which is how a second stage fits
  on one row without a stage column. The loop is a different button, `Linger`,
  `Again` with `lose_hp {4+X}` — 4, then 5, then 6, exactly Slay the Spire 2's
  climb. And the two exits are gated against each other with the new
  `needs <Choice> <op> <n>` form: `Abstain`'s heal is offered only to someone who
  never got in (`needs Immerse = 0`), `Exit Baths` only to someone who did. That
  gate is load-bearing — without it the line is "bathe until nearly dead, then
  heal", which is what the original refuses to allow and what an earlier draft of
  this event accidentally permitted.

  The event uses only effect tokens that already exist, so it needs no new
  `EffectSystem` handler to run. Its *gains* are tuned to this game — +1 Max
  Health a dip, Abstain heals 3 — while its *costs* are still Slay the Spire 2's
  3, 4, 5, 6, which at a 5–10 Health pool makes the water a poor trade at every
  depth. The scaled costs are written down beside it in the doc; swapping is two
  cells, which is the point of the sheet being upstream.

  **Battleworn Dummy** (Slay the Spire 2, Glory) is the second event, and it is
  the one that proves the format bends. Its dialogue is verbatim; its *mechanic*
  can't be, because the original is three turns of combat against a dummy of
  chosen HP and this game has neither turns nor HP bars to swing at. What ports
  is its actual shape — pick your own difficulty, then go and prove it, on a
  clock. The 75 / 150 / 300 HP settings become **beat a game in 5 / 3 / 1
  attempt(s)**, and the three turns become **three games**:

      Setting 1  add_goal "beat a game in 5 attempts or fewer" for 3 games -> gain_scroll 1
      Setting 2  add_goal "beat a game in 3 attempts or fewer" for 3 games -> gain_chest small 1
      Setting 3  add_goal "beat a game in 1 attempt"           for 3 games -> gain_chest large 1

  Attempts were already the right currency: shields **are** the tries (§3.2) and
  `GameLoop2.attempts()` already counts them, so "beat a game in 1 attempt" asks
  nothing new of the run — only a checklist row to hang it on. `add_goal` gains a
  `for <n> games` window for this, and event goals get **their own section of the
  post-game checklist**, kept apart from the enemy goals: an enemy goal is a debt
  that hits you when missed, an event goal merely expires, and rendering them
  alike would misrepresent which one bites.

  It also earns the sheet two new columns. An `add_goal` event does not finish in
  the modal — it finishes on the checklist, up to three games later, long after
  the modal closed — so its two endings have nowhere to live in a choice's
  `Result`. **`Goal Met` and `Goal Missed`** are event-level, because they belong
  to the event's voice rather than to the option taken: the Dummy congratulates
  and insults you in exactly the same words whichever setting you picked.

  **Unrest Site** (Slay the Spire 2, the Overgrowth) is the third, and it was
  authored as a deliberate test of how far the format bends. It bent in exactly
  one place. The event only appears at **70% HP or below** — the whole bargain is
  about being hurt, and without that gate "heal to full" is a free top-up the
  curse buys nothing for — and nothing in the sheet could say so: `Tier` gates on
  the ladder, `Where` gates on the map, neither gates on the *player*. So there
  is now a **`Requirement`** column, the state gate, `hp <= 70%`.

  What it did **not** need a column for is the more interesting half. Unrest Site
  introduces a **third kind of objective**, and it arrives entirely through a
  token:

      Rest Anyways    heal_full; add_curse "you use a rest site to replenish
                      health" -> lose_hp 2
      Kill the Trees  lose_max_hp 2; gain_chest small 1

  An enemy goal is a **debt** — miss it and it follows you and hits. An event
  goal is a **bonus** — miss it and it merely expires. A **curse goal** is
  neither: a standing objective you want to *not* meet, that costs you every time
  you do meet it, for the **3 games** it lasts. It is the first thing in the game
  that punishes you for succeeding at the wrong thing, and its checklist rows
  read **purple** so the one objective you are trying to avoid never looks like
  the ones you are chasing.

  The rule that fell out is worth keeping: **a new kind of consequence should
  cost a token, not a column.** `add_curse` carries the kind, the kind picks the
  section and the colour, and the sheet never learns what a curse is. A
  `Goal Type` column would have been the tempting wrong answer — a new value for
  every kind, and a blank on every event that isn't it.

  (Not to be confused with the shelved `CurseData` / `data/curses` system,
  §5 of the spec. Same word, different thing: a curse goal is a checklist row,
  not a card.)

  Changed from the original, both requested: Max Health lost drops 8 → 2, and the
  random Relic becomes a small chest — which the outcome text was already
  describing, since the byrd spirits "drop a small box at your feet". At 5–10 Max
  Health, losing 2 is a 20–40% cut where 8 of 75 was 11%, so Kill the Trees is
  now the sharper option rather than the safe one.

  Curses are authored in a **new `curses2.0` sheet** and referenced by id —
  `add_curse poor_sleep` — the same relationship an item has with `statuses2.0`,
  so a curse's condition, penalty and lifetime are written once and any number of
  events can hand out the same one. Six columns: `Curse | Game | Condition |
  Penalty | Timer | Image`. The checklist row is **generated** from Condition +
  Penalty rather than authored as prose, so a curse's text cannot drift from what
  it does — the mistake the legacy `curses` sheet made. Two curses so far, and
  they are deliberately different flavours: **Poor Sleep** fires on something in
  the *real game you go and play* ("you use a rest site to replenish health"),
  **Injury** on this app's own state ("you go below half health"). Both `lose_hp
  2`, both 3 games — the same window `add_goal` uses, so the player is never
  tracking two countdowns at different speeds.

  **Punch Off** (Slay the Spire 2, the Underdocks) is the fourth event, and it
  does something no event has done yet: it **moves the player**.

      Nab              add_curse injury; gain_chest small 1
      I Can Take Them  play_game tag=mecha -> gain_loot 1; gain_chest small 2

  `play_game tag=mecha` drops them into a random game carrying that tag, off
  their route — `mecha` is a real tag on the `games` sheet with 14 games behind
  it. The game spawns its enemy and is played under the ordinary rules; beating
  the robots *is* beating the game, and the `->` payload lands on the far side.
  Then they **choose**: stay at that game if it is connected on the map, or
  return to the node they came from. Which is worth naming, because it is the
  inverse of where this whole entry started — a dead end *forces* a round trip on
  you, and this is the one event that hands the choice back. An event that begins
  as "two robots are fighting over some treasure" ends up being about routing.

  `gain_loot` is authored as a category rather than as `gain_scroll`: it resolves
  to a scroll today, since scrolls are the only loot type there is, and widens on
  its own as more are added without an event row being touched.

  And Punch Off needed **nothing** from the events sheet — no column, no
  rearrangement. Both of its new capabilities arrived as tokens, which is the
  rule from the entry above holding up under the first event authored after it.

  Format, column reference, DSL and what is still missing (two generators, the
  requirement check, the placement seed, the badge, the two checklist sections,
  `play_game`, the modal): `docs/event-sheet-authoring.md`.

- **`_xlsx_surgery` can create a sheet now.** `curses2.0` did not exist in the
  workbook and `write_grid` can only write to a sheet that does — it resolves the
  part through workbook.xml by name. `add_sheet(name)` appends an empty
  worksheet, which means keeping four things in agreement or Excel calls the file
  corrupt: the part itself, its `<sheet>` entry in workbook.xml, its Relationship
  in workbook.xml.rels, and — the easy one to miss — its Override in
  `[Content_Types].xml`, without which the workbook opens with the sheet silently
  absent. A new part also has to join `_entries`, not just `_dirty`, since that
  is the list `__exit__` writes from.

- **`_xlsx_surgery` dropped every row it wrote to an empty sheet.** `write_grid`
  matched `<sheetData>…</sheetData>` and nothing else, but a sheet that has never
  held a row writes it **self-closing** — `<sheetData/>`. Writing the first rows
  of `events2.0` therefore resized the sheet's `<dimension>` and wrote
  no cells, and said nothing about it. It matches both forms now and raises if it
  finds neither, so the failure can't be silent again.

- **An unknown item `Type` no longer becomes a passive in silence.** The sheet
  spells Vajra and Oddly Smooth Stone `Status`, a word `KIND` had never heard of,
  so both fell through the `KIND.get(…, 0)` default to PASSIVE — and a PASSIVE
  unwinds its grant when the item leaves, which for these two would quietly take
  the status back. `status` maps to PICKUP (grant once, keep) and an unrecognised
  `Type` now prints a warning naming the item instead of defaulting quietly.

- **It opens fullscreen now, and it is the right kind of fullscreen.** The layout
  was always meant to be played fullscreen and the project never went fullscreen
  — `display/window/size/mode` was unset, so it launched in a 1280×720 window,
  and there was no toggle anywhere in the game.

  It opens **borderless** (`mode=3`, Godot's `FULLSCREEN`) rather than exclusive
  (`4`), and that is a decision rather than a default: this game's loop is
  *leaving* it to go and play a real video game and coming back to report, so the
  player alt-tabs out several times a run. Exclusive makes every one of those a
  mode switch — black screen, resolution change, and sometimes a window that
  comes back on the wrong monitor. Borderless swaps instantly. Exclusive is still
  on the list for anyone who wants it. **F11** toggles from any screen (handled
  by the `Settings` autoload, so no screen has to forward it), **Settings →
  Display** offers all three, and the choice persists to `user://settings.cfg`.

  Worth writing down, because it is the fact the previous entry's whole
  one-screen exercise rests on: **fullscreen does not give the layout more room.**
  `stretch/mode` is `canvas_items` over a fixed 1280×720, so the logical viewport
  is 1280×720 on a 1080p monitor, a 1440p monitor and a 4K one alike — the same
  page, drawn bigger. Measured at 1920×1080, 2560×1440 and 2560×1600 to be sure.
  Fitting 1280×720 *is* fitting the screen.

  One thing did change with it: `stretch/aspect` goes from the default `keep` to
  **`expand`**. `keep` letterboxes anything that isn't 16:9 — a 16:10 monitor got
  bars top and bottom, an ultrawide got them at the sides — while `expand` hands
  those pixels back as real canvas (16:10 → 1280×**800**, 21:9 → **1706**×720).
  It can only ever give *more* than the base size, never less, so the one-screen
  guarantee is untouched and the tests that pin it still read as a floor. Checked
  on all four shapes: no bars, no scrollbars, borderless, covering the screen.

---

- **The whole overworld on one 720p screen.** The page had been growing a row at
  a time and was 130px past the bottom of the window it ships at; it now fits
  1280×720 with no scrollbar in either axis, in every phase, at every board size
  up to 7×7. Nothing was hidden to get there — every cut was a thing being drawn
  twice.

  **The HUD strip is gone.** Once the verbs moved out it was Health, Shields and
  a status strip, and the **board was already drawing all three on the hero** —
  `♥ hp/max` under the portrait, the shield pips over it, the player's status
  pips between them. The panel was quoting the board back at itself for 44px. The
  vitals / stats / pickup signals now land on the hero (`BattlefieldView.
  refresh_hero`, split out of `refresh`), so a Hollow Heart off a kill-drop moves
  Max Health on screen the instant it lands, which is what the strip was for.

  **The Tier / Push / Bombs row went the same way**, one commit after it arrived.
  The board draws those too, and always did: its pressure bar ends `▦ 4×4 · Low`
  and its toolbar buttons are literally `⇤ Push (1)` and `✸ Bomb (3)`. The
  choosing verbs — Bash, Dash, Transmute, Scramble — keep their chip row under the
  offering, because nothing else was drawing those.

  **The header is the title and one `☰ Menu`.** Save, New run and Main menu were
  three buttons parked across the top for the whole run and none of them is
  pressed while a decision is open, so they are menu entries now. The 🗺 Map
  wasn't admin — it is the road the offering is choosing the next step of — so it
  moved into the offering's own heading row, on the right.

  **The hover preview is one line** instead of a framed panel with a 64px
  portrait (84px → 22px). The popup draws the enemy at full size now; what a
  hover is for is the fastest read on the way past, so the line carries the
  enemy, the goal, and the **tries** — which is where the shield-grant preview
  landed when the HUD slot it used to live in went away.

  **Scrolls are tokens on the pack strip**, beside the relics, with a small Read
  above each. A scroll is a thing you carry and spend exactly like a Usable relic
  is, and it had been getting a titled panel of its own — first at the foot of
  the page under the log, then a second heading inside the pack. **The result
  line** moved off the bottom of the page into the panel that asked about the
  game, where it is the third copy of something that already toasts and is
  already in GameLog.

  **The board is fitted to a HEIGHT budget as well as a width one**
  (`FIELD_HEIGHT_BUDGET`). It had only ever been fitted across, which kept a 7×7
  board inside its column but still ran it off the bottom of the window; the cell
  edge now takes the smaller of the two fits. It binds on nothing but the big
  boards — a 4×4 is capped by `CELL_MAX` long before either budget is the
  constraint.

  And the **checklist rows wrap**. A level-up clause on one unwrapped CheckBox
  claimed 772px as its minimum width, which is what had been putting a horizontal
  scrollbar under the entire page.

---

- **The stats moved to what they do, and a card asks before it commits.** Two
  changes to the overworld's layout, both undoing the same problem: a decision
  and the things it needs were on opposite ends of the page.

  **The HUD is the player now, and nothing else.** It used to be twelve numbers
  in one strip across the top — Health, Shields, Tier, Bash, Dash, Push,
  Transmute, Scramble, Bombs, Keys, Scrolls, Chests — which is a strip nobody
  reads. Health and Shields stay where they were, top left, because they are what
  is true about *you*. Everything else went to sit under the thing it is spent
  on: **Bash / Dash / Transmute / Scramble** on a chip row beneath the offering,
  since every one of them changes what is on the table; **Tier / Push / Bombs**
  on a chip row beneath the board, since every one of them acts on the field. A
  charge you can fire from where it is drawn (Dash, Scramble) is a button there —
  which also retires the duplicate Dash and Scramble buttons that used to sit
  above the cards while their counts sat on the HUD. One that needs a target
  (Bash and Transmute pick a game; Push and Bombs pick an enemy) is a readout
  whose tooltip says where it actually gets pressed. **Scrolls** moved into the
  pack, which is where a carried thing belongs — they had their own panel at the
  foot of the page, below the whole two-column stage, filed under the log.
  **Keys and Chests came off entirely**: Keys are deferred and unauthored (§4),
  and a chest is redeemed the moment it lands, so its count was a zero the player
  never saw move.

  **Clicking a game opens it rather than taking it.** The offering was a routing
  decision made on a click, so every fact that decision needed had to be printed
  on the cover: a route badge, a pace warning, the tries it grants, a repeat
  bonus, a 🗺 Map button, a Beatable row, and the Bash/Transmute verbs. Seven
  stacked rows per card — which is why the covers had to be *halved* when the
  offering moved in beside the board, and the offering still ran taller than the
  board next to it. So the click asks instead. **`GameChoiceModal`** opens on the
  game: the **optimal path from there drawn as the real route ladder** — the same
  arrowed shortest-path graph the 🗺 map window shows, no longer one click
  further away than the decision it informs — beside the game at full cover size,
  its type and year, the tries, the pace, your record in it, and the enemy waiting
  there with the goal you would actually be playing for. Under all of it, the
  three buttons that answer the card: **Travel**, **Bash**, **Transmute**. The
  modal decides nothing itself — each button calls the same public verb the cards
  always called (`pick` / `bash_choice` / `transmute_choice`), so a headless test
  drives the run exactly as before.

  The card, freed of all that, is the **cover, the name, and the Amulet's flag**
  when it is the one — and the cover goes back up to 150x200 from the 105x140 it
  had been squeezed to.

  The ladder itself is now **`RouteLadder`**, lifted out of `RunMapModal` so the
  map window and the popup draw one graph from one place rather than two that can
  drift.

---

- **Statuses where you fight, items you can read, and a dev panel worth opening.**
  Four changes, all about seeing what the run is doing to you.

  **Statuses are on the board now.** The player's draw as art pips between the
  hero's portrait and their health — tries / who you are / what is riding you /
  what is left of you, top to bottom. An enemy's draw *below* its box, under the
  ❤/⚔ row. Those two badges were printed over the middle of the art at full size
  and were covering the enemy you were trying to recognise, so they are smaller
  now and sit straddling the box's bottom edge, leaving the picture the whole
  cell. Every pip carries the full hover text, built in one place
  (`StatusData.tooltip_for`) so the board, the enemy card and the HUD chip cannot
  drift apart: name and stack count, what that side DOES, the live line at that
  stack, and whether it decays. The enemy card grew a proper status row too — art,
  name, and the clause spelled out rather than left to a hover, since the card is
  where you have already stopped to read.

  **The pack separates reading from spending.** Clicking an item's tile opens an
  ItemInfoCard — big art, description, rarity / behaviour-class / charge / source
  chips, tags, and a Use button when it can fire. Firing now lives *above* the
  tile instead of on it: a Usable item gets a Use button, and a charged item gets
  a battery — one rectangle per charge, filling left to right, Isaac's active bar
  turned on its side — which becomes that same Use button at full. So the strip
  answers "how long until I can" and "can I now" in the same pixels, and
  inspecting an item can no longer spend a charge by mis-clicking it.

  **The dev panel is rebuilt** from three grant lists into four tabs. GRANT:
  items, scrolls, and statuses with a player / current / all / random target
  picker and a stack count, listing each status's mode on the side it is about to
  land on. RUN: vitals, every board verb, gold, banked chests, level, and games
  played (the difficulty tier is derived from it, so the panel moves the count
  rather than pretending the tier is a field). BOARD: spawn any goal-enemy or
  boss, and per standing body — by instance id — stun / push / bomb / defeat /
  remove, or hang a status on it. FLOW: jump to any game, heal, clear the board,
  force the win or the loss. Everything routes through the same public API the
  game uses, so the panel cannot drift into testing a path nothing else takes;
  three small public methods were added for the ones it needed
  (`GameLoop2.despawn` / `apply_status_to`, `Overworld2.travel_to_game`,
  `GameState.verb_value`). It also had two plain bugs: it built its layer visible
  and then flipped it, so the first `` ` `` press did nothing and only the second
  opened it, and its panel had no opaque background, so the whole overworld read
  straight through the tool you were using.

  `test_run_history.test_newest_run_comes_first` was asserting run ordering by
  comparing the two runs' PATHS. `_walk` follows an unseeded start roll and stops
  at the first dead end, so two runs can honestly walk the same route — the test
  failed perhaps one run in ten for a reason that had nothing to do with ordering.
  It now asserts on the outcomes, which is what it was actually testing.

- **Statuses 2.0: two sides, authored independently.** The first cut derived both
  halves of a status from one shared Condition + Reward, with Buff/Debuff deciding
  which behaviour each half got. That made the interesting cases unauthorable, so
  the sheet now carries an **`On Player Effect`** and an **`On Enemy Effect`**
  column, one per prose cell, and each names what that side DOES:

      <verb> "<condition>" [decay] [-> <reward>; <reward>; …]

  `goal` is a standing objective of the holder's own that pays when met; `clause`
  is ANDed onto goals and required; `bonus` is optional and claimable. `decay`
  sheds a stack on completion. Because the verb carries the behaviour, **Buff /
  Debuff drives no mechanic at all** — it is the HUD tint and the collection
  filter, nothing more. Marked is the case that motivated it: a `clause` with
  `decay` on the player and a paying `bonus` on the enemy, which one shared
  condition could only ever half-express. A `clause` may not carry a reward (it is
  a requirement, not a payout) and the generator rejects one rather than dropping
  it quietly; either side may be blank, which reads as inert.

  **Fractional time windows now read as time.** An `{expr}` hole can carry a
  format, and `{1+(1/2)^(X-2):hours}` renders as "1 hour 30 minutes" instead of
  "1.5 hours" — a window is something the player holds against a clock, not
  arithmetic to do mid-run. Rounded to the nearest minute, so Dexterity at five
  stacks reads "1 hour 8 minutes" rather than "1 hour 7.5 minutes".

  **Two relics hand statuses out**, the Slay the Spire pair that grant these same
  two stats there: **Vajra** is rewritten from "+1 Bash" to **"+1 Strength"**, and
  **Oddly Smooth Stone** is ported in from the legacy `items` sheet as **"+1
  Dexterity"** (art copied to `images2.0/items/`). Both stay `Pickup` items firing
  `item_acquired`, the shape Vajra already had, so the status lands when the relic
  is taken and stays for the run. Vajra was the spec's and README's stock example
  of a passive verb bonus; those references now name what they are actually
  describing instead.

  Condition text also gained `[singular|plural]` markers, so a status reads
  "increased 1 time" at one stack and "increased 3 times" at three rather than
  picking one and being wrong at the other.

  Sheet edits go through a new **`tools/_xlsx_surgery.py`**, which rewrites one
  sheet's two XML parts and copies every other zip entry through byte-for-byte —
  an openpyxl round-trip of this workbook silently drops its seven charts. It
  resolves a sheet's part BY NAME through the rels, because the number in
  `sheetN.xml` is not the sheet's rId (`items2.0` is rId4 and lives in sheet4.xml
  only by coincidence) and guessing that mapping is how you edit the wrong sheet.

- **Statuses 2.0 — balance by rewriting goals** (`statuses2.0`, spec §13). The run
  had no lever between "an item that grants a number" and "an enemy with a harder
  goal", so a location or an event had nothing to reach for. A **status** is that
  lever, and it works on the only currency the game has: it bolts a **clause onto
  a goal**. One status is authored as two pieces — a `Condition` and a `Reward` —
  and the four ways they can be arranged *are* the system. **A buff on the player**
  is an extra standing goal on the checklist ("If the difficulty is increased 2
  times, gain +2 Small Chests, +2 Bashes") that pays out every game you satisfy it.
  **A buff on an enemy** welds "and ‹condition›" onto that enemy's goal — required,
  so it is harder to remove. **A debuff on the player** welds its clause onto
  *every* enemy's goal and sheds a stack each game you complete one. **A debuff on
  an enemy** hangs an optional bonus off it — "and if you get 3 achievements, gain
  +3 Small Chests" — claimable for the reward. So a buff pays you and taxes the
  enemy; a debuff taxes you and pays out on the enemy, and each direction has its
  own counter. Three statuses ship: **Strength** and **Dexterity** (buffs, Slay the
  Spire) and **Marked** (debuff, Mewgenics). Stacking is **Intensity** — a second
  Marked is one Marked at 2, not two Markeds — and only debuffs decay, once per
  game rather than once per goal, so a game where you cleared four followers can't
  wipe a four-stack debuff whole. A buff persists for the run, because a buff *is*
  the reward and a timer would only make it a worse item.

  The sheet gained two machine-readable columns beside its prose (added by
  `tools/_statuses_sheet_setup.py`, which patches the two XML parts it needs
  instead of round-tripping the workbook through openpyxl and dropping its seven
  charts). `Condition` and `Reward` carry `{expr}` holes over **X**, the stack
  count, so a status can scale on whatever curve it likes: Strength counts a flat
  `{X}` while Dexterity's window is `{1+(1/2)^(X-2)}` hours — 3h at one stack, 2h
  at two, 1.5h at three, tightening toward a floor of one hour while the reward
  grows. `tools/generate_status_tres.py` normalises `a^b` into `pow(a, b)` and
  every integer literal into a float (Godot's `Expression` does integer division,
  so `1/2` was 0 and Dexterity's one-stack window came out as `pow(0, -1)` hours),
  and emits `[singular|plural]` markers the runtime resolves against the live X —
  one authored string reads "+1 Small Chest" and "+3 Small Chests" correctly.

  Runtime: statuses on the player live on `GameState.player_statuses`; statuses on
  an enemy ride the **body**, in the `GameLoop2` stack entry, so one applied to the
  current game's enemy is still on it when it walks onto the board. Both save.
  **`GameLoop2.goal_text_for(entry)` is now THE goal line** — the checklist, the
  enemy card, the scroll target picker and the headless `PlaySession2` driver all
  ask for it rather than reading `GoalEnemyData.goal`, which is only ever the
  unmodified stem. (Collection, the Atlas and the note modal still show the
  authored goal: they describe the enemy, not the run.) Content reaches the system
  through a new **`apply_status`** effect — `apply_status marked 2 target=all` in
  the item Effect DSL, with `player` / `current` / `all` / `random` targeting — and
  the player reports against it through `beat_game`'s new `claims` argument, which
  resolves **before** the board does, so beating an enemy and claiming its bonus in
  the same game pays both. The HUD grew a status strip under its numbers, and the
  report checklist grew the extra goal rows and bonus rows. 40 new tests in
  `test/test_statuses.gd`.

- **12 new games and 21 games' worth of new connections** ported from the
  spreadsheet (An Amazing Wizard, Atomic Owl, Barda, Katanaut, Nadir, Roulette
  Hero, Sandwalkers, Sir We Have an Orc Problem, Sword of the Necromancer and its
  Resurrection, Tiny Auto Knights, Tower Fortress), taking the catalog to 830. All
  five Atlas skies rebaked.

- **A way onward, a way out, and somewhere for a score to land** — three things
  the run was missing. **(1) The hub rule.** On a well-connected game the offering
  shows three of dozens of neighbours, and the seeded subset could come up all
  dead ends: Slay the Spire has 138 connections and 80 of them lead nowhere, so an
  unguarded draw stranded the run there about one time in five. Standing on a game
  with more than `HUB_CONNECTIONS` (20) connections now guarantees at least one
  card with more than `ONWARD_CONNECTIONS` (2) of its own. It takes the LAST slot,
  so it can never displace the reachable amulet, and it only ever offers a
  neighbour that exists — at a small node the thin offering is the honest shape of
  the graph and is left alone. **(2) Escape.** Some games won't go down. After
  `ESCAPE_AFTER_ATTEMPTS` (5) lost runs — past the shields any game grants, so the
  player has been paying Health to keep trying — an **🏃 Escape this game** button
  appears under Completed Game and leaves the game at any time without beating it.
  The BOARD resolves as it does on a missed goal — the goal-enemy walks onto it and
  follows you — and that is the price, paid twice over by the time the button
  shows; it exists to make the way out visible to a stuck player, not to discount
  it. But **an escape is not a beat**: the run doesn't bank the game (so no
  repeat-beat Dash, and the Atlas doesn't mark it), the "after beating a game"
  items don't fire, and neither the run's nor the lifetime beaten tally moves. The
  run clock still advances — the time was spent and the board closed in either
  way. A plain missed *report* still credits the game as it always has; walking
  away is the case that isn't allowed to count. Undoing back under the line takes
  the button away again. **(3) Rating flows into the tier list.** Submitting a score on the
  ★ Rate prompt now opens the tier-list board on top, so the score lands somewhere
  the player can see it and drag it into a row while the game is still fresh.
  "Maybe later" still just closes — declining to rate shouldn't hand you a screen
  you didn't ask for. `TierListScreen` sizes itself the way `Collection` does while
  it's there, which is what it always claimed to do.

- **Six more games, a new character, and a loadout that isn't the same twice** —
  the spreadsheet grew and the build caught up with it. `Roguelikes.xlsx` now
  carries **814 games and 1133 connections** (Into The Grid, Serpent's Gaze,
  TumbleSeed, Dark Light: Survivor, Arc Seed, For The Warp — every one of them
  wired into the influence graph, none an orphan), re-imported through
  `import-games-godot.py` with covers resolved and all five Atlas skies re-baked.
  **Regent** (Slay the Spire 2) joins the roster as the eleventh character, and a
  chunk of the existing roster was re-authored — Ironclad opens on 2 Bash,
  Manager on 2 Push, Minä on 2 Transmute, Zoe on Dash + Push, and several
  level-up conditions and rewards were rewritten (Isaac's now grants a Small
  Chest **and** a Scramble, which the reward parser reads as both).

  The sheet also gained a **Random** column, and with it a starting loadout that
  is not fully known until the run begins: `start_random` is N points spent
  across Bash / Dash / Push / Transmute / Scramble / Bombs when the run starts
  (`GameState.roll_start_random`), one independent roll each, so two points may
  land on the same verb. **Keys is deliberately out of the pool** — it is a verb
  on the sheet but nothing in the build opens with one yet, and a run that rolled
  its whole loadout into Keys would open on nothing at all. Erratic Deck and
  Rodney bring their whole loadout this way; the character screens show it as a
  gold **🎲 N random** pill rather than pretending to know which verbs a run will
  get, and the roll is announced to the toast channel and the run log when it
  happens, because a loadout that differs run to run otherwise just reads as the
  character screen being wrong.

- **The offering and the board on screen at once, and a beat between them** —
  four fixes to the stage, all of them one complaint: you could not see the run.
  **(1)** The offering had a full-width band above the two-column stage, so the
  cards you were choosing between and the enemies closing in on you were a scroll
  apart — the two halves of the same decision, never visible together. It now
  sits in the **left column above the checklist**, beside the board, which costs
  the covers half their size (`COVER_SIZE` 210×280 → 105×140) and buys the whole
  decision in one screen. Every badge row on a card is pinned to a whole number
  of lines, so a title that wraps no longer pushes its cover out of line with the
  rest of the row. **(2)** The board ran off the right edge. Its cell was a
  constant 84px while the grid grows a column per difficulty tier, so a 7×7
  Insane board needed 1395px of a 1280px page and the far columns were simply
  clipped away. The cell is now **fitted to a width budget**
  (`BattlefieldView.fitted_cell`) — full size at 4×4, tighter as the ground opens
  up, never below a readable floor — and the pressure strip and combat toolbar
  **flow** instead of adding their labels up into a minimum the whole panel had
  to honour. The page's scroll is `AUTO` rather than `DISABLED`, so anything that
  ever does overflow stays reachable instead of being cut off. **(3)** The report
  checklist's tick boxes were Godot's stock glyphs — a hairline outline drawn for
  a light editor theme, which against this palette read as an empty gap.
  `UITheme` now **draws its own**: a 24px, 3px-bordered box, gold-rimmed when
  empty and green-filled with a heavy tick when answered, and the whole row goes
  green with it. **(4)** The resolve animation — the only place the run's
  consequences are ever shown — used to hand straight back to the next offering
  the instant the last tween landed. It now hands over to a **Continue button**
  that says what just happened, so the strike and the advance get a beat to be
  read in before the screen moves on.

- **Backward influences are legal, and the completion stats count the whole
  catalog** — three corrections to rules that were stricter than the game is.
  **(1)** `tools/check_map_sync.py` treated any connection pointing at a game
  with an earlier year as an integrity violation. But Year is when a game became
  available to *influence* others, not when it stopped being *developed*, and a
  roguelike is very often a decades-long project — HyperRogue (2012) taking an
  idea from Crypt of the NecroDancer (2015) is a real event. Backward edges are
  now reported for eyeballing (a mistyped year looks identical) rather than
  rejected, and `tools/map_layout.py`, which was silently dropping them along
  with every same-year link, now draws all 1120 connections — the ones that can't
  use the downward comb sweep upward into the older game instead. **(2)** The
  Collection's *Enemies beaten in (x / y)* filtered `y` by game type, on the
  reasoning that an enemy only spawns at a game of its own type — but a survivor
  **follows you across games of every type**, so any enemy can be beaten at any
  game, and both denominators are now the full roster / full catalog. **(3)** The
  report and standing checklists lead with the **goal** and name the enemy after
  it (*"Defeat 10+ spiders — Spider"*), since the goal is the part being read
  for. Stun's wording caught up with the turn ladder too: it costs one **turn**,
  which the scroll and the enemy card now price against the current pace instead
  of promising "skips its next attack".

- **Amulet pressure: the enemies speed up as you close in** — the run had one
  difficulty axis and it ticked on its own, which made routing one-directional:
  the Amulet is the win condition, so every step toward it was strictly good.
  Enemies now take **more turns per game the nearer the Amulet you stand** — 1 at
  five hops or more, 2 at three or four, **3 at two or fewer** — where a turn is
  one action: strike from the front column, or step a column closer. One turn is
  exactly the strike-then-advance the loop always resolved, so the far band is
  the old game unchanged and the near bands are that beat repeated. Route wide
  and you fight a slow stack for more games; bum-rush and you fight a fast one
  for fewer, and the followers on your tail decide which is right. Everything
  else falls out of the same rule rather than being special-cased: an enemy two
  columns back now walks in **and** swings inside one game, a **stun** costs one
  turn (a third of a game at the doorstep, a whole one in the wilds), and
  **fulfilling a follower's goal** holds its fire for every turn of the game, so
  it's worth *more* the harder you push. Alongside it the battlefield now
  **gains a column and a row on every difficulty step** — 4×4 at Low up to 7×7 at
  Insane, on top of any Mine-r Constructions — which is the counterweight: the
  tier that makes the enemies heavier also gives you more ground to lose before
  they arrive. Both halves are on screen before you commit: a colour-coded
  **strip across the top of the board** (`⏱ ENEMY TURNS ×3`, a three-rung ladder,
  the hop count that caused it, and the board's size and tier), a line on **every
  offered card** saying whether taking it speeds the enemies up or slows them
  down, a badge on **each body** reading `×2` swings or `in 2` games with the
  threat colours following that rather than the raw column, freshly-grown cells
  that **light up and pulse**, and a resolve that **plays turn by turn**
  (`TURN 2 / 3`) instead of collapsing into one slide. See §7.4 of
  `docs/games-first-redesign.md`.

- **The Atlas rearranges itself, and grew a year-ringed second layout** — a filter on the
  Collection's Constellations used to dim stars where they stood, leaving the
  survivors scattered across their neighbours' holes. It now hands them to the
  new **`AtlasLayoutBuilder`** — a GDScript port of `tools/bake_atlas.py`'s
  layout half — and the sky is packed from scratch around whatever is left, with
  its own capitals. Filtering to Deckbuilders draws the deckbuilders' own
  constellations in ~120 ms; the whole catalog re-lays in ~0.5 s; and with
  nothing filtered the baked sky is still shown untouched. A **Layout** picker
  adds a second arrangement of the same graph: a **radial timeline**, one ring
  per release year with the earliest at the centre (Rogue 1980 dead middle, 43
  rings out to 2026), and the 83 games with no connections ringed around the
  outside. Only 712 of the graph's 1,115 links are
  tree branches, so branches draw solid and cross-links fade — `AtlasLayout` now
  carries a `parent` array so the view can tell them apart. Both modes honour
  every filter.

- **The route map fits its window** — the "Map to the Amulet" ladder is built
  inside a floating panel, and a `PanelContainer` takes whatever its children
  claim on the way in and never gives it back. A five-step route measures
  ~1090×668, so the window simply *became* that: 1787px tall, most of it below
  the bottom of the screen, legend and half the rungs unreachable, route still
  clipped. The window now sizes itself after the layout pass, and the opening
  view **zooms the route down to fit** (never up, and never past legible) so you
  see the whole road rather than a quarter of it and a scrollbar.

- **Traditional transmutes off its type, and the record follows the character** —
  Transmute kept the source's game type, which made it useless on a Traditional
  roguelike: trading one long haul (5 tries, not 3) for another is no relief. A
  Traditional game could become a random game of any *other* type. That is now a
  **setting** (Settings ▸ Transmute) rather than the law, and it is **off** by
  default — same-type is the rule every other type follows, and a Traditional
  player who wants Traditional games should keep getting them. Separately, the
  level-up row on the report checklist gained a **Notes** button — keyed to the
  (game, character) pair, the way an enemy note is keyed to (game, enemy) — and
  every defeat is now banked against the **character** as well as the game, so a
  character's page carries *Enemies beaten with* and *Levelled up at*.

- **The new sheet roster, and a board that can grow** — the catalog is up to
  **804 games and 1,115 connections** (47 games and 115 links added, every one of
  them with cover art), and the 2.0 rosters gained six goal-enemies (**Numbskull,
  Wringer, Gigantic Vermin, Nemean Chariot** off Hades, **Ice Slime**, **Spider
  Kitten**), two bosses (**Scylla**; **Mom's Heart**, which had been sitting on
  the sheet without a `.tres`), and one item — **Mine-r Construction**, which
  needed a rule the runtime didn't have. The battlefield's 4 x 4 was a pair of
  constants; it is now `GameLoop2.grid_cols()` / `grid_rows()`, base 4 plus one
  per copy of the item owned, so the board **gains a column of distance and a
  lane** the moment it's picked up (§7.3). The bodies already standing keep their
  column — the board grows behind them — but the overflow queue walks onto the new
  lane at once, and losing the item puts anything it would strand back in the
  queue rather than off the edge. The backdrop is rebuilt only when the size
  actually changes, so the repaint costs nothing on every other refresh.

- **The map is the star chart now** — "🗺 Map" (the header's, and the one on
  every offered card) opens the **Atlas with the route drawn across it**, and the
  layered ladder of decisions floats over it in a **movable window**: drag it by
  its header, and the sky underneath stays live — pannable, zoomable, clickable.
  The two halves are wired together: **clicking a game on the ladder flies the
  chart to it** and opens its card, **⌖ Frame route** puts the whole corridor back
  in frame, and framing keeps clear of whichever side the window is parked on, so
  the route is never centred underneath it. A card's map routes the chart from the
  game being *considered* — its star wears an **IF YOU GO HERE** marker in ember,
  between the green you-are-here and the gold Amulet — and the corridor drawn on
  the sky is the same graph as the ladder, edge for edge. The choose-your-start
  panel is the one exception: no chart is raised there, since a route drawn across
  the sky would point straight at the game the run is a search for.

- **Clearing the Amulet game wins the run** — and says so: the end screen reads
  **🏆 YOU WIN — THE AMULET IS YOURS**, names the game you took it on and how many
  games the run lasted, and closes the road strip on that game in gold.

- **The end of a run is a screen** — a finished run no longer just prints a line
  over an overworld that's still sitting there. `RunOverScreen` opens over the
  board with the verdict (**🏆 THE AMULET IS YOURS** / **💀 THE RUN ENDS HERE**),
  how it ended (*"Health hit 0 at Scourgebringer — 5 steps short of the
  Amulet"*), the run in numbers — character, games played and beaten, health,
  relics carried, difficulty reached, how far the Amulet still was, what was
  still following — and **the road you walked** as covers and arrows, closing on
  the Amulet with a dashed arrow across the stretch a lost run never covered
  (the same picture Run History draws). From there: another run, the run laid
  over the Atlas, the menu, or dismiss it to look at the board it ended on.

- **The board gets to finish** — reporting a game used to start the resolve
  animation and change the screen out from under it in the same breath: the
  offering came back, the page scrolled to the top, and the strike and the
  advance played to nobody. The run's state still moves on instantly (nothing
  waits on a tween), but the **view** is held: the stage keeps the shape it had
  while you were playing until the board has finished, and only then does the
  offering — or the end-of-run screen — take over. The advance was also being
  measured against a stale overflow-lane token, so an enemy walking onto the grid
  read as "didn't move" and never slid at all; the lane is now detached as well
  as freed, like every other layer on the board.

- **Every offered game says where it puts you** — above each card, before the
  art: **🏆 THE AMULET — the run ends here**, **★ OPTIMAL — n steps left** for a
  game on a shortest path, **→ Sideways** for one that's no closer, or **↩ Detour
  +n** for ground given away. Read off the same BFS the "Map to the Amulet" modal
  is layered from, so a card's badge and the map it opens can't disagree.

- **A map on every card** — a **🗺 Map** button above each cover (on the offering
  *and* on the choose-your-start panel) opens the optimal path to the Amulet **as
  it would stand if you took that game** — the whole road, not just a distance
  number. From the start picker the destination is drawn but deliberately not
  named (*The Amulet — ???*): the panel gives away the distance and nothing else.

- **The Atlas says where you are and what you came for** — the you-are-here and
  the Amulet used to be one more thin ring among the owned / hovered /
  transmuted rings. They're markers now: a halo, a cased ring pair and a printed
  badge (**YOU ARE HERE**, **THE AMULET — 5 STEPS**), drawn over everything and
  at every zoom, with an arrow parked on the edge of the view pointing the way
  when one is off screen. The header gains **📍 You** and **🏆 Amulet** buttons
  that jump to either end, the HUD carries the run in one line (*📍 Downwell → 🏆
  Rack and Slay (5 steps to go)*), and both are keyed in the legend.

- **A clicked game shows its whole cover** — the Atlas card used to crop the box
  art to a 248×124 letterbox. The card is the panel you opened to *look* at the
  game, so it now fits the entire picture to the card's width (scaled down, never
  cut, if that would make it too tall). The stars themselves still inscribe art in
  the circle the packing reserved for them.

- **Filters on the Collection's Constellations** — a filter row above the sky:
  **Constellations** (6 / 8 / 12), **Library** (owned / downloaded / not owned),
  **Type**, **Record** (beaten / never beaten / amulet won / has notes) and
  **Region** (one constellation), with a Clear button and a live *"88 of 757
  games"* count. Filters combine.

  A filter **re-lays the sky** rather than dimming stars where they stand.
  Dimming leaves the survivors scattered across the holes their neighbours left
  — a picture of the full catalog with gaps in it, not a map of what you asked
  for. So the survivors are handed to `AtlasLayoutBuilder` and laid out from
  scratch: filtering to Deckbuilders gives you *the deckbuilders' own*
  constellations, cut around their own capitals (Slay the Spire, Balatro, Luck
  be a Landlord, …). It takes ~120 ms for a slice like that and ~0.5 s for the
  whole catalog. With nothing filtered the **baked** sky is drawn untouched —
  it is the one that shipped and the one you have a sense of place in.

  **Region** is the exception that stays measured against the baked sky: a
  rebuilt sky cuts its own regions, so "games from the Slay the Spire
  constellation" has to keep meaning the canonical constellation. The capital
  count (6 / 8 / 12) picks which baked sky is the base — each is its own file
  (`atlas_layout_c6.tres` / `_c12.tres`) since the cut changes every region —
  and changing it clears the Region filter. The filter row only exists in the
  Collection's catalog view; a run's Atlas has no filters and never moves,
  because routes are drawn across it.

  **Right-drag is the pan button.** Left-drag still pans, but the left button has
  to decide between "moved the map" and "picked a star" and only counts as a pan
  past 5px; the right button only ever pans, so it moves the sky a pixel at a
  time.

- **Two layouts: Constellations and Tree** — a **Layout** picker at the head of
  the filter row switches how the same graph is arranged. *Constellations* is
  the star chart: hubs with their influence trees packed around them, with the
  **83 games that have no links at all scattered in a halo around the whole
  sky** instead of being packed in among the constellations as one-star
  "components" — they aren't part of any constellation, and out there they read
  as what they are: the catalog's unjoined edge. The halo is jittered but never
  overlapping: stars are dealt into three concentric bands so anything angularly
  adjacent is separated radially, and the ring's radius is solved from those
  bounds rather than picked.

  *Tree* is a radial timeline: **one ring per release year**, earliest at the
  centre. Rogue (1980) sits dead middle, 1996 is a ring, 2025 is a ring 108
  games wide, and the **83 games with no connections at all** are ringed around
  the outside. Rings are spaced by *time*, not by rank, so the years nobody
  shipped in (1981, 1985, 1988–89) read as real gaps and the 1980s are sparse
  while the 2020s are dense — which is the shape of the catalog. A ring is
  widened past its year's place only if it has too many games to fit otherwise.

  Within a ring, a game sits at the bearing its **branch** put it at, nudged
  apart only where two would touch. Re-spacing each ring evenly would be simpler
  but every ring would pick its own phase, and a game would end up at an
  unrelated bearing from its parent — branches would cross the disk rather than
  run out along it. The influence graph is not a tree either (only 712 of its
  1,115 links are branches), so branches draw solid and cross-links drop to a
  whisper. The tree honours every filter too.

- **"Beatable:" on the offering** — while choosing where to travel, a card shows
  small portraits of the enemies you have **already beaten at that game before**:
  the enemy standing there now, and anything currently following you. It is not a
  prediction — it is your own record saying this pair has worked, which is
  exactly what you want while deciding where to drag a follower. Hovering a
  portrait gives the goal, how many times it fell there and whatever note you
  wrote. A card with nothing proven stays clean.

- **Per-game enemy notes** — games now remember **which enemies were beaten on
  them**, and you can write down how. Every enemy line on the end-of-game
  checklist carries a **🗒 Notes** button on its right; the button shows a pen
  once something is written, so an annotated row reads at a glance. Ticking the
  goal (or a follower you also cleared) logs that enemy against that game.

  On a game's Atlas card, **🗒 Notes — beaten enemies (n)** opens the list: each
  enemy's **art**, its goal, how many times it fell there, and your note under
  it, most-beaten first. Notes can be **edited or deleted** from there as well as
  written on the checklist — you often only work out how you beat something after
  the run is over. Deleting clears the note alone; how many times the enemy fell
  there is a record of fact, not a note, and stays.

  The Collection's **Enemies** tab shows the same record from the other side:
  each enemy's detail lists the **games it has been beaten in**, with cover,
  count and note in the same format, editable in place. The **Games** tab carries
  the mirror of it — every enemy beaten at that game.

  Both sides carry a completion stat as **x / y**: an enemy's *Games beaten in
  (3 / 808)*, a game's *Enemies beaten in (4 / 77)*. `y` is **every pairing that
  could be recorded, which is all of them**. It used to be filtered by game type,
  on the reasoning that an enemy is *rolled* for a game of its own type — but
  spawning isn't the only way an enemy gets beaten somewhere. A survivor
  **follows you across games of every type**, and clearing its old goal records
  it against whatever you were playing at the time, so an Action enemy beaten
  during a Deckbuilder is ordinary. The type filter was excluding real, reachable
  pairings, which is why both call sites had to guard the display against reading
  *5 / 3*.

  A note belongs to the **pair**, not to the enemy — the same goal-enemy turns up
  on many games and how you cleared it is a fact about that combination. Notes
  are written where you actually beat the thing, which is when you remember how,
  and the Atlas panel is read-only. Stored in `game_stats.json` next to the rest
  of the lifetime record.

- **A star's rim is its genre; in the Collection, its middle is your record** —
  a game you've never played is drawn **solid in its own genre colour**, and one
  you have wears a **silver** pip once beaten or a **gold** one once you've won a
  run on it. Gold outranks silver, since winning a run implies beating it and the
  rarer fact is the one worth seeing. Putting the record in the core rather than
  on the rim keeps the sky readable **as genre at every zoom**, and a record
  reads as something *gained* rather than as the absence of dimming — the earlier
  "unplayed games are dimmed" rule is gone, since it washed out most of a catalog
  nobody has finished.

  The record is drawn **only in the Collection's Constellations**. During a run
  the sky is about the run — the route, where you stand, what you've bashed — and
  a lifetime marker competes with that, so the middles stay empty there. The
  info card still carries the numbers in either view, in the Collection's own
  vocabulary: **⚔ Beaten** and **👑 Amulet won**.

- **"Show constellation" in the Collection** — the Games tab gains a button that
  opens the whole catalog as the star chart, in **pure-catalog mode**: no run is
  laid over it. No route to the Amulet, no path taken, no you-are-here or Amulet
  rings, no strike-throughs on games bashed this run, and a transmuted node shows
  the game the catalog says lives there rather than what was pasted on it. It is
  titled *Constellations* rather than *Atlas* to make the difference plain.
  "Beaten" means the lifetime record here, where the in-run Atlas also counts what
  you've beaten on the way. Same sky, same layout — only what's drawn over it
  differs.

- **Run History, over the map** — the main menu's Run History is no longer a
  stub. Every finished run is kept as **the route it actually walked**: covers
  left to right in the order played, an arrow between each pair, the Amulet
  closing the row marked won or lost. A run that died short of the Amulet shows
  a **dashed** arrow across the stretch it never covered. The screen sits **on
  top of the Atlas**, so the strip is the route in order and the sky behind it is
  where that route went; **Show on map** throws a run onto it. Runs are written
  by `GameLoop2._finish_run`, now the single exit from a run, so one can't end
  without being recorded, and they persist in `game_stats.json` (capped at 40).

- **Bash and Transmute on the map** — a **bashed** game's star is struck through
  in red and every link into it turns red, because those routes no longer exist;
  its card says so, and so does any connection touching it. **Transmute is now a
  paste onto the spot**: it used to be a property of one offering, held locally
  by `Overworld2` and cleared on every move and scramble, so it evaporated the
  moment you walked on. It now lives in `GameLoop2` as node → replacement,
  survives moving, scrambling and saving, and the node plays that game for the
  rest of the run. `GameLoop2.game_at()` is the one place that answers "what game
  is actually here". The node keeps its place on the graph, so the map draws the
  pasted game's cover at the old spot with an ember ring and its card names both
  **Now** and **Was**; a connection card keeps naming the *original* games —
  the influence claim is between those — and adds a line saying what has been
  pasted over an endpoint.

- **Connection proof, and a card for the links themselves** — clicking a *line*
  on the Atlas now opens a card showing **both games side by side**, the
  influencer on the left with an arrow to the game it influenced, the claim in
  words ("X inspired Y"), and the **evidence** underneath. Links flagged in the
  sheet as a sequel or the same studio say so. A source that's a URL gets an
  **Open source** button; the ~280 that are notes ("check folder", "game
  credits") are shown as written rather than dressed up as links. Either game can
  be inspected from the card. Clicking a star still wins over a link under the
  same cursor, since near a hub the pointer is always over some line.

  This needed data the importer had been discarding. `Roguelikes.xlsx`'s
  `connections` sheet carries a **Source** column (884 of 1000 rows) and a
  **Dev/Series Relation** column (114 rows); `import-games-godot.py` read only
  the two game names and dropped both. `GameData` gains `influence_sources` and
  `influence_relations`, index-aligned with `games_influenced`, and the importer
  now carries them through. This closes the README's long-standing "connection
  proof" roadmap item — the evidence was gathered years ago and simply wasn't
  being imported.

  **Re-importing also caught the catalog up with the spreadsheet**, which it had
  drifted behind: **6 games** (How Many Dudes?, Inkbound, Mystery Chronicle: One
  Way Heroics, One Way Heroics, Runeveil, Zoominoes) and **11 net connections**
  that were authored in the sheet but had never reached `data/games/`. The
  catalog is now 757 games / 1000 connections, up from 751 / 988. This changes
  which routes exist, so runs will differ.

- **A staleness guard on the baked skies** — `data/atlas_layout*.tres` are
  generated and committed, so they can silently fall behind the catalog: a
  half-failed import, a hand-edited `.tres`, a merge that took one side. Star
  count alone never caught it — add a connection between two existing games and
  the count is identical while the map is wrong. The Atlas tests now rebuild the
  edge set from `data/games/*.tres` and compare it to each baked sky, and check
  every star is drawn at the size its real connection count says. A failure names
  the offending connection and tells you to re-run `tools/bake_atlas.py`.

- **The Atlas — all 751 games as a star chart** — a new full-screen map
  (`scripts/ui/AtlasView.gd`, opened from the main menu's **✦ Atlas** button, or
  from the run map's **✦ Star chart** button). Every game is a star: size is its
  connection count, the outline colour is its `GameType`. Games are grouped into
  **eight constellations** around the highest-degree hubs — Slay the Spire,
  The Binding of Isaac, Vampire Survivors, NetHack, FTL, Hades, Balatro,
  Spelunky Classic — with each game joining whichever capital it reaches in
  fewest hops. Detail follows zoom: dots and constellation names when zoomed out,
  links in the middle, every star named up close. Clicking a star isolates it —
  its links light up, the rest of the sky dims — and opens a card with the cover
  art, release year, connection count, home constellation, distance from its
  capital, and a **Play the real game** button where there's a launch target.
  While a run is under way the shortest path to the Amulet is drawn over the sky
  as an **ember trail** (green behind you, ember ahead), so the run map and the
  atlas are the same picture at two altitudes.

  There is **one sky per game filter**. Setting the path filter to *owned* (or
  *downloaded*) opens a different, independently laid out map — 457 games, its
  own capitals, Enter the Gungeon promoted where Balatro sits on the full map —
  because a route through an unowned game doesn't exist for that run and drawing
  it would be a lie.

  Positions are **baked, not computed at runtime** — `tools/bake_atlas.py` writes
  `data/atlas_layout*.tres`, and `import-games-godot.py` re-runs it for every
  filter, so editing the spreadsheet moves the sky. Inside a constellation each game orbits the game
  that influenced it, with subtrees packed as discs around their parent; a
  subtree's radius is *measured* from its realised layout rather than bounded
  from its children's, because the nested bound doubles at every level and threw
  deep chains thousands of units into the void. The bake verifies that no two
  stars overlap at their drawn radii and fails rather than writing a bad map.
  `Settings.game_filter` never moves a star — the atlas is the whole catalog.

Highlights from the most recent Godot sessions (newest first). The
spreadsheet-driven content below regenerates via the `tools/` importers, so
re-run them after pulling and review the diff.

- **Choose where you start, save the run, and bash that refills the slot** — a run
  now opens on a **choose-your-start panel**: three games, each a **different game
  type**, each **5–7 games from the randomly chosen amulet** (`RunGraph` retries
  the amulet until three genres can all fill that band rather than quietly
  offering a shorter route). The start is where you *begin* — no enemy spawns and
  no shields are granted — and its neighbours become the first offering.
  **Saving works end to end**: the overworld's **💾 Save** button names a run, the
  run keeps an **autosave** that is rewritten every time it moves and cleared the
  moment it ends, and the menu's **Continue** list resumes either. A save now
  carries all three halves of a run — GameState, `GameLoop2`'s enemy stack and
  destroyed games, and the overworld's own screen (the cards on the table, the
  game in play, the loot tray) — so a resumed run picks up exactly where it
  stopped. **Bash** still destroys a game for the rest of the run, and now
  **refills the slot it vacated** with another game *connected to where you are
  standing*, rolling a fresh goal-enemy for the replacement while every untouched
  card keeps the enemy it was already showing (bashing or transmuting one card
  used to silently re-roll the others). With nothing left to connect to, the slot
  goes with the game; bashing the **amulet game** or the **last card on the table**
  is refused, since both end the run rather than shape it. Also fixed: the
  overworld's registration as the mounted map was wiped by the run reset that
  immediately follows it, which had left scrolls unreadable and overworld actives
  (Ride the Bus) unusable for the whole run.

- **Shields are the tries: an attempt tracker, and a two-column playing screen** —
  Block is gone and **Shields** take its place as the *runs you get at a
  game*. Selecting a game grants **3** (or **5** for a Traditional roguelike);
  every run of it you lose is one tick of the new **attempt tracker**, which spends
  a shield, and once they're gone a lost run costs **1 Health** (0 Health ends the
  run there). Whatever is left when you report the game absorbs the followers' hits
  and then **expires with the game** — shields never bank forward. **Anchor** moved
  to a new **`game_selected`** trigger so its +1 Shield is a genuine extra try
  before you play, not a reward afterwards. While a game is in play the screen is
  **two columns**: on the left what you drive — the game, Play / Rate, the attempt
  strip, a tightened one-line-per-row checklist and Completed Game — and on the
  right what you read, the **battlefield with the pack (inventory + loot) under
  it**. Both halves fit one screen, where stacking them didn't. The stage keeps
  that shape **between games too** — the board is never hidden, and the checklist
  becomes a **standing-goals list** ("What you need to do": the character's
  level-up challenge and every follower's outstanding goal, tinted red once it's
  in the front column), so what you owe is answerable *before* you commit to a
  game rather than only after. The board draws the pool as
  **pips on the hero** and a tick pops one with a floating `-1 ◆` — or flashes the
  hero red for `-1 ♥` once the shields are gone. Each offered card shows the tries
  it grants, and since the pool is empty between games, hovering a card previews
  that grant in the HUD's Shields slot (`Shields +5`) instead of a flat 0.

- **Rating on a button, a bonus for rematches, revisits that redraw, and pickups
  that show their effects** — the tier-list prompt no longer pops itself up after
  a game; it opens from a **★ Rate** button (on the report panel, and on the
  select screen for the game you last reported), and the modal now actually
  covers the screen instead of leaving the board live behind it. Beating a game
  you have **already beaten this run** grants **+1 Dash**, called out as
  "⚡ Gain +1 Dash" above that game's cover in the offering (and on its hover
  preview), so doubling back is a real routing option; the clear is recorded on
  the run (`GameState.beaten_games`) and on the lifetime per-game tally the
  Collection and tier list read (`GameStats`). **Arriving** at a game salts the
  offering draw, so coming back to a node hands you a *different* subset of its
  neighbours rather than replaying the same three cards. Picking anything up now
  reports itself immediately: the HUD repaints off the state signals (Health /
  Max Health / verb counts no longer wait for the next game to resolve) and
  `GameState.add_item` diffs the run resources across the pickup to post a
  "Lunch: +2 Max Health, +2 Health" line — the toast strip is mounted on the
  overworld again, so those lines are visible at all.

- **Random Sized Chest + roster/content refresh** — the Vampire Survivors
  characters' level-up reward is a **Random Sized Chest**: the roll picks the
  chest's SIZE (Small 1 / Medium 2 / Large 3 / Huge 5 items) on the same
  75/20/5-with-a-10%-bump ladder as every other rarity draw
  (`Data.CHEST_SIZE_CHOICES`), rather than the rarity of what's inside. Ported
  **Poe Ratcho** and **Antonio Belpaese** plus new games, goal-enemies, and
  bosses from the sheet.

- **Inventory and loot beside the board; covers at box-art scale; the overworld
  split into three files** — the player's pack (inventory + a loot tray) stands
  in a column to the RIGHT of the battlefield grid, so a drop waits there to be
  claimed or skipped instead of standing on a cell. Cover art is drawn at its
  real 3:4 shape and ~1.5x bigger on the choice cards (210x280), in the
  Collection, in the rate-game modal, and on the report panel, which shows the
  game you went to play next to the enemy you went to beat. `Overworld2.gd` shed
  ~1000 lines to `BattlefieldView.gd` (the board, its animation, the Push/Bomb
  toolbar) and `EnemyInfoCard.gd` (the inspect card); the duplicated rarity rolls
  collapsed into `Data.roll_rarity_step` / `roll_item_rarity` and the
  crisp-texture helpers into `UITheme`.

- **Art reorganised into `images2.0/`** — every asset the games-first build uses
  moved to `images2.0/{games,items,enemies,bosses,characters,scrolls}/`, resolved
  from each sheet's `File` column. `images/` keeps only the pre-2.0 art that
  surviving `data/` resources still load.

- **Enemy footprints and multi-cell positioning** — an enemy occupies its whole
  `Size` footprint (`1x2`, `2x1`, `2x2`, or a shaped box like `2x3 L 90 CC`), and
  a placement is legal only when every solid cell is free. That single rule gives
  the board its behaviour: a wide body enters closer to the player and strikes
  sooner, a big body is a wall that stalls the queue behind it, an L leaves
  exactly the gap its notch describes, and **Push** needs the entire footprint to
  fit one column back. Art draws across the full bounding box and hit-testing
  follows the mask, not the box.

- **The MMBN-style grid battlefield with inline drops** — followers are drawn on
  a grid (columns = distance, rows = lanes) with the player on the left, 4x4 at
  the run's opening tier and a column and a row wider on each step past it.
  Enemies enter at the back, close one column per TURN (see the amulet-pressure
  entry above), and strike once any of their cells touch the front column; an
  overflow queue waits off-grid and slides on as space frees. Every defeated enemy's drop appears as loot to claim
  or skip instead of opening a reward screen.

- **Push + the Manager, and Deckbuilder promoted to a first-class game type** —
  **Push** (spend a charge to shove a follower one column back, delaying its next
  attack) arrived with the **Manager** character from Raccoin. The game types are
  now **Action / Deckbuilder / Traditional / Strategy** — `deckbuilder` and
  `traditional` were tags on Strategy and are authored on `GameData.type`
  directly, so each type draws its own goal-enemy pool.

- **Games-first item rewards and active item effects (§8)** — `items2.0` behaviour
  classes are wired end to end: `Pickup` (one-shot `item_acquired` effects),
  `Triggered` (the dominant `game_beaten` hook — Anchor, Burning Blood, Meat on
  the Bone), `Charged, N` (D6, Wand of Wishing), `Usable` (Ride the Bus), and
  `Passive` (Vajra's +1 Bash). Chests bank through `GameState.grant_chest` and
  redeem into `RewardScreen`s when the board is idle.

- **The games-first cut (§11)** — the simulated combat modes are gone: the
  deckbuilder / action / strategy scenes and scripts, combat cards and statuses,
  potions, spells, dice, and the combat enemy stat blocks were all removed (they
  live on in git history). What replaced them is `GameLoop2` — the goal-enemy stack,
  the games-beaten clock, the difficulty tiers and their boss rounds — plus
  `ScrollSystem` (identify-by-reading scrolls), the tiny Health / Max Health /
  Shield model, and the bash / dash / transmute / scramble / push verb layer.
  **The real video game you go and play is the combat.**
