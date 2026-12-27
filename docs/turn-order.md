# Turn order: what fires first

One game, from the click on the map to the last screen after the report, in the
order the code runs it. Everything here resolves the instant a button is pressed;
the board's animation afterwards only replays it.

The spec says *why* each rule is what it is (`docs/games-first-redesign.md`, §2.1,
§3.2, §7.4, §19.5). This doc only says **in what order**, which the spec never
gathers in one place and which is the first question every new item, ability or
status raises: *is my hook early enough to see X, or late enough to see Y?*

**This doc is checked.** Under each section is an ` ```order ` block naming one
function and, line by line, pieces of its source that must appear in that order.
`python3 tools/check_turn_order.py` (CI, Content pipeline) fails when one goes
missing or moves above the line before it. When it fails, read what changed, then
fix the section's prose and its block **together** — never loosen a snippet just to
make it pass. A change that adds a step (a new signal, a new phase of the report)
should add a line to the block as well as a sentence above it; nothing can check
for a step the doc has never heard of.

A rendered view of this doc lives as a private page (*Turn Order Codex*) for the
owner. It is regenerated from this file; this file is the one that is true.

Legend used below: **signal** is a `TriggerBus` / `GameLoop2` signal; **items**
means relics and pack pieces answer it (§0); **board** means the enemies or the
ground act; **☠** marks a step that can end the run.

---

## 0. How any one trigger fires

Every "items" step goes through `GameState.fire_run_item_triggers(hook)`:

1. **Relics, in the order you got them** (the inventory, oldest first). Only the
   relics with a trigger on this hook are walked (`_items_answering`, kept until
   what is held changes); the rest have nothing to do.
2. **The equipped weapon.**
3. **Pack passives**, in `LootPassives.active()` order — Blueprint copies and Link
   Cable neighbours included.
4. Each checks its **gates** first — its `if_…` conditions, then its loot
   conditions, then `once_per_game`, then `every N` — and only if all pass do its
   effects run, one after another, through `EffectSystem`.

A trigger that causes something else (gold, Health lost, a kill) fires *that*
hook right there, nested, before the outer trigger moves on to the next item. The
one loop guard: gold paid **inside** another trigger does not ask the pack
passives about `gold_gained` again. Relics are still asked, and the gold always
lands.

```order
scripts/autoload/GameState.gd :: fire_run_item_triggers
_items_answering(trigger_name)
_fire_source_triggers(item, trigger_name
equipped_weapon
not (nested and trigger_name == "gold_gained")
LootPassives.active()
```

```order
scripts/autoload/GameState.gd :: _fire_source_triggers
_trigger_gates_pass(trig, ctx_extras)
_loot_gates_pass(trig, ctx_extras, loot)
once_per_game
"every"
_run_trigger(item, trig, ctx_extras, loot)
```

## 1. Picking a game

`Overworld2._begin_game`, one click on the map, before anything is played:

0. **The floor is cleared**: any loot still lying on the board is gone, before
   this game's bodies walk on (`DropQueue.clear_floor`). The haul screen has
   usually swept it already (§ the screens after); this catches a game that
   ended without one, or a piece put down between games.
1. The game's and the character's **rank bars** are noted, for the end screen.
2. **Starting gear**, first game of the run only. Then **Nightmare's copies**,
   if a Nightmare was played since the last game: the exact copies of the piece
   it destroyed go into the pack, and what does not fit is offered.
3. **Shields**: 3 Temporary Shields, 5 for a Traditional roguelike, fewer on some
   Fractures. *Then* signal `game_selected` → items (Anchor's +1 lands on top), the
   speedrun clock starts, the overlay updates. Before the board, so a body that
   walks on into a full board and crashes into you (§7.3a) meets this game's
   shields rather than going straight to Health.
4. **The board is set up** (`GameLoop2.choose_game`):
   - the last game's lost runs, ticks and records are wiped;
   - a **spawn event** is counted — the board can grow and the tier can step here;
   - board: **Undying** bodies from last game stand back up, first;
   - board: the game's enemy is placed, then the second body (plus any a Fracture
     adds), each running its spawn-time abilities as it lands;
   - on the 4th spawn event, board: the **capstone boss** walks on →
     signal `boss_spawned` → items;
   - and if the tier stepped, a new **location** is dealt
     (`docs/locations-design.md`) → signal `location_changed`. Dealing it runs
     none of its "when entered" effects: those wait for the next game picked;
   - last, board: a location **waiting to be entered is entered** — its arrive
     effects (bodies of its tag, tiles lit, poops stood up), once, on top of
     everything this pick put down. That is the location this very pick dealt,
     or one dealt since the last pick (a game's end, a lost run), or the run's
     first, dealt by `start_run` before the start was picked. A Scramble does
     not enter it. Nothing pops up: the run's first location was shown on the
     entrance screen, and a difficulty up's is step 5's card toast, with the
     chip glowing until it is clicked.
4′. Signal `game_started` → items (Ice Cube's chance to Freeze a random enemy):
   the board is set, so the bodies this game brought are there to be picked.
5. The **difficulty step** is announced, if step 4 crossed one: a card toast of
   the new tier and the location it dealt, with its art.

```order
scripts/redesign2/Overworld2.gd :: _begin_game
_drops.clear_floor()
GameLoop2.rank_start =
_grant_start_gear_once(game)
_grant_nightmare_copies()
GameLoop2.grant_selection_shields(game)
_commit_board(game, enemy, tier)
GameState.fire_run_item_triggers("game_started"
_announce_difficulty_step(tier_before, board_before)
```

```order
scripts/autoload/GameLoop2.gd :: choose_game
_clear_attempts()
_count_spawn_event()
_pay_revivals()
_add_to_grid(inst, enemy
_spawn_second_body(
_capstone_if_due(
```

```order
scripts/autoload/GameLoop2.gd :: _capstone_if_due
_land_capstone_boss(type_key, tier)
_location_if_due()
```

```order
scripts/autoload/GameLoop2.gd :: enter_location
location_id = loc.id
location_arrival_due =
location_changed.emit(location_id)
```

```order
scripts/autoload/GameLoop2.gd :: choose_game
_capstone_if_due(escort_type, escort_tier)
land_location_arrival()
```

```order
scripts/autoload/GameLoop2.gd :: grant_selection_shields
GameState.shields += n
TriggerBus.game_selected.emit(
```

## 2. While you play

All player-driven, any order, any number of times; each press resolves fully
before the next can happen.

- **Tick a goal (Yes)** — one hit on that body (`GameLoop2.fulfill`) → the kill
  chain (§6). A survivor with Health left is **stunned** instead. A body it
  kills with **Freeze**'s every-game row ticked then **freezes** where it stood
  (`_freeze_remains`), after its kill has paid.
- **Tick Freeze's every-game row** — arms it; nothing pays until the report
  (step 1b). On a body already beaten this game it freezes it on the spot, and
  unticking thaws a body it froze this game.
- **Tick a bonus / status goal** — pays through `EffectSystem` at once.
- **Use loot** — signal `loot_used` plus the kind's own (`card_used`,
  `potion_used`, `bomb_used`, `wand_used`) → items.
- **Open a chest** (here from the pack, or later off the haul's table) — its gold
  is paid, then signal `chest_opened` → items (Bundle of Fireworks stuns a random
  enemy, each copy picking its own), then its relics are shown.
- **The weapon** — `weapon_charged`, `weapon_hit`, `weapon_stunned` → items; a hit
  runs the kill chain.
- **A bomb** — one hit to each normal body in the blast (bosses take none), mines
  caught in it go off; kill chain, no loot drop.
- **Lose a run** — the enemies take a turn (§3).
- **A rank-up** — any XP above (a goal ticked, a game beaten) can rank the game or
  the character up. Its reward (a song, a title letter or a look) is drawn and
  saved there and then, as ever, but its toast is **held** for the post-game
  wheel (`RankRewardQueue`, while `Overworld2.holds_rank_rewards`): the RANK UP!
  banner only says a reward is waiting. Radio holds lining the song up next as well.

```order
scripts/runtime/ChestLoot.gd :: open
GameState.change_gold(paid)
TriggerBus.chest_opened.emit(
ItemDropModal.open(
```

```order
scripts/autoload/Cosmetics.gd :: _refresh_unlocks
_save()
RankRewardQueue.offer(reward_entry(key))
_announce(key)
changed.emit()
```

```order
scripts/autoload/GameLoop2.gd :: fulfill
cleared_this_game[instance] = true
_damage_enemy(idx, GOAL_HIT)
_defeat(e, true, res, fell, record, rift)
_freeze_remains(instance)
_stun_survivor(instance)
```

## 3. A lost run: the enemies' turn

`GameLoop2.log_attempt`. The only thing that moves the board during a game, and
everything in it is put back by Undo.

1. **Snapshot for Undo**: the board, Health, gold, both shield pools, your
   statuses, your inventory.
2. Signal `run_lost` → items, **before anything swings**: what an item hands out
   for a lost run (Ripple Basin's +1 Temporary Shield while no goal is done) is
   armour against this very turn's swing, not a consolation after it. Stone
   Calendar's 2 Stun on every 7th is on the board in time to stop this turn too.
3. **One enemy turn** (`attempt_turn` → `_resolve_enemy_turn`):
   - **a0. The ground first.** Every body standing on a tile fires its turn-start
     effect (fire adds Burn, so the halved damage is on it before it swings). A
     body can die here → kill chain. Then signal `enemy_turn_started` → items
     (Noxious Fumes poisons the two columns nearest you).
   - **a. Each body in board order gets ONE action:** already dead → skipped;
     **stunned** → sits it out; **frozen** → a Luck roll at
     10% a Freeze stack, and a hit sits it out the same way (it has no Stun to
     wear); (on an *extra* turn only, the **Censer** holds the
     front columns out); an **intent** (Ritual, Defensive Stance, a spawner, a
     thief's getaway) → does that instead; **can't reach** → Ruthless bodies hit
     whatever is in the way, the rest wait for the step; **in reach** → an
     invisible body is revealed, then it swings → the hit chain (§7) ☠, and the
     ground it swung from charges for swinging (glass adds Bleed, §7 step 6′) —
     a shot that hits a poop in its way is a swing too.
   - **b. The step.** Every body that hasn't acted closes a column, into free rows
     only. Entering a tile fires its on-enter effect (a mine goes off; ice adds
     Freeze and then slides the body on the way it came, square by square, each
     square entered firing again); loot lying there is pushed aside; the off-grid queue slides in as cells free. A body
     whose way is blocked tries Trample, then Agile's diagonal, and only then, if
     a **blocking unit** (a poop) is in the way, strikes it for its own damage instead of
     stepping. A unit that breaks pays its On Destruction there and then.
   - **c. Turn-measured statuses wear off** — the one place a Stun stack ticks down,
     and only on a body that sat THIS turn out. A Stun laid on a body after it
     acted (Bleed's coin flip on its swing, a Web it stepped into) costs its NEXT
     turn, rather than wearing off before it ever cost one.
   - **d. Rituals complete.** A body whose Transformation Ritual has counted its
     turns (the turns it *took*, so a stunned one is not one) becomes its next
     phase where it stands: the Coven becomes the Tormentor, with the phase's
     name, goal, picture and abilities, at whole Health. At the END of the turn,
     so its last turn as itself was a whole one; on an extra turn too.
4. The **lost-run spawn roll**, Luck included: a hit walks a body of this game's
   type on at the back column and resets the ladder; a miss climbs a rung. A hit
   is a spawn event, so the board can grow and a capstone boss can arrive →
   `boss_spawned`, and a new location can be dealt (§1).
5. **Hunger** (a player with it, `docs/players-design.md` §4): a run lost with
   the stomach already at 0 costs 2 Health. After the board's blow. ☠
6. The log line, then the animation replays the turn.

```order
scripts/autoload/GameLoop2.gd :: _walk_one
if fits_at(enemy, row, col - 1, inst):
push_through
move_diagonal
damage_unit(cell, hit)
```

```order
scripts/autoload/GameLoop2.gd :: log_attempt
_attempt_snapshots.append(_run_snapshot())
attempt_costs.append("turn")
TriggerBus.run_lost.emit(
attempt_turn()
_roll_lost_run_spawn()
HungerSystem.run_lost()
attempt_logged.emit(
```

```order
scripts/autoload/GameLoop2.gd :: attempt_turn
_resolve_enemy_turn(turn, res)
_board_snapshot()
_check_stack("end of turn")
```

```order
scripts/autoload/GameLoop2.gd :: _resolve_enemy_turn
_fire_turn_start_cells()
TriggerBus.enemy_turn_started.emit(
_index_of(inst) < 0
is_stunned(entry)
_frozen_out(entry)
censed_cols > 0
_take_intent(entry, res, taken)
can_strike(entry)
_ruthless_strike(entry, res)
_reveal(entry)
_take_hit(enemy_damage(entry), res)
_enemy_hit_you(inst, hit)
_pay_recoil(entry, res)
_wear_statuses(entry, &"attack")
_fire_attack_cells(entry)
_attack_riders(entry, hit, res)
_advance_stack(
_wear_statuses(entry, &"turn",
_finish_rituals(res)
```

```order
scripts/redesign2/Overworld2.gd :: log_attempt
_board.capture_positions()
GameLoop2.log_attempt()
_announce_attempt_turn(
_board.animate_resolve(
```

## 4. Handing the game in

The report button — beaten, missed and escaped all come through here.
`Overworld2.report` calls `GameLoop2.beat_game`, whose numbered steps are:

- **0.** Status payouts (enemy bonuses, your status goals), while every body
  they're claimed against is still on the board.
- **1.** Goals ticked *on the report* take their hit, all at once → kill chain;
  survivors are stunned. A body a goal kills with Freeze's row ticked freezes
  where it stood (not one cleared Burn's way).
- **1b.** **Freeze's every-game rows** pay: each armed body still standing takes
  its 1 Stun, in time to sit out the extra turns of 2a / 2a′. (Goals ticked earlier resolved in §2.) Burn's `instead`
  clears count as hits but not as goals met. Then the **end-of-game bill** is
  priced (Amulet pressure, +1 if nothing died, +1 always on an escape), and the
  game stops being in play.
- **2a.** board: **Predatory Scent** — if you had status goals and met none, those
  hunters take one extra turn; the Censer holds the front out of it. ☠
- **2a′.** board: **Fracture 8+** — the whole board takes one extra turn after a
  game won or escaped. ☠
- **2b.** **Status bills** (Burn's 3 damage), while shields still stand → hit chain.
- **2c.** Signal `game_ending` (not on an escape) → the **curse cards' bills**,
  while shields still stand: Decay's 1 damage is a hit a Shield can stop, and
  Regret's Health for loot carried is not (`docs/loot-passives.md` §18).
- Per-game loot counters and the lost-run tracker reset.
- **3.** Your status **clauses** tick, if any goal was completed this game.
- **3b.** Your **game-measured statuses** wear off (Bleed, Stun on you).
- **4.** board: **tiles** burn down a game.
- **4b.** board: **Fading** bodies tick (one that runs out dies, no loot); *then*
  **Restless Remains** corpses rise.
- **5.** **Potion statuses** run out.
- **5′.** board: the **end-of-game bodies** walk on (not for a teleport out). They
  act from your next lost run. One that finds the board packed shoves its lane
  into you, and the game's leftover shields still stop those hits.
- Leftover Temporary Shields **expire**, or **Barricade** banks them as Shields
  (what stood at this point is `shields_left`, Knight Cap's gate).
- The game's checklist record is cleared.

Then, back in `Overworld2.report`:

1. The **floor is left for the haul screen**, which sweeps it onto its table
   as it opens (`Overworld2._open_post_game`: every piece on the board is offered
   there once, and what is not taken is gone); the **report chest** is queued (beaten, not escaped); status penalties are announced; each kill is recorded to the
   Atlas and the character.
2. An **event** is rolled for after the haul (not on a detour); the **Devil
   Room** is in the bag for any player but Batsaac (`docs/deal-rooms-design.md`).
   Then the **deal chance** is rolled
   (`DealRooms.roll_after_game`) for a bonus deal door that opens before that
   event: Batsaac's after a clean game, never on the first; anyone else's — what
   their relics add, Book of Revelations and the like — once a difficulty up, after
   the game it lands in, hurt or not. **Goat Head** makes that last one certain,
   for Batsaac too. A game the player opened a **shop** at
   queues its button.
3. Signal `game_beaten` (any report but an escape, won or not) → items (Burning
   Blood), every charged item +1, Harvesting, the toast, the overlay.
4. Signal `game_won` (goal met) → items; then `game_perfected` (won with no lost
   run) → items.
5. (There is no game's own loot any more — removed 18 Nov 2026; a game pays its
   chest and its bodies' drops.)
6. Bookkeeping: game marked played, the clock's split banked, the run's **escape
   streak** counted (an escape +1, anything else back to 0; five earns the
   Abandon Hat, `docs/customization.md` §7), beats and perfects
   recorded (won only), the repeat-visit Dash.
7. **Level-ups**: the character's, then any Mask characters'.
8. **Event goals** resolve and tick; games played +1; a difficulty step is
   announced.
9. **Hunger** (a player with it, `docs/players-design.md` §4): the game costs 1,
   or — handed in with the stomach already at 0 — 2 Health. Last, so food the
   haul is about to hand over cannot save you; eat before you hand the game in. ☠
10. The **animation** replays the extra turns of 2a / 2a′, then §5.

```order
scripts/autoload/GameLoop2.gd :: beat_game
_resolve_status_claims(claims)
_resolve_instead_claims(claims)
_damage_enemy(idx, GOAL_HIT)
_freeze_remains(int(inst))
_stun_survivor(int(inst))
_pay_every_game_rows(res)
end_of_game_price(escaped)
game_in_play = false
_predators(claims)
Fracture.extra_turn()
_resolve_status_demands(claims, res)
TriggerBus.game_ending.emit(
_clear_attempts()
_tick_player_clauses(goals_completed)
_wear_player_statuses()
_decay_tiles()
_tick_fading()
_raise_corpses()
_expire_timed_statuses()
_land_end_of_game_bodies(spawns_owed, escaped)
GameState.banks_shields()
_clear_game_record()
```

```order
scripts/redesign2/Overworld2.gd :: report
GameLoop2.beat_game(
_queue_report_chests(
_announce_status_penalties(res)
_record_defeat(played_game, cleared)
EventSystem.roll_for_arrival(slot_here)
DealRooms.roll_after_game(_deal_rng, GameState.games_played)
ShopSystem.is_shop(slot_here)
TriggerBus.game_beaten.emit(
TriggerBus.game_won.emit(
TriggerBus.game_perfected.emit(
GameState.note_game_played(
RunTimer.finish_game(
GameState.note_game_beaten(
_apply_level_up()
_resolve_event_goal_rows()
GameState.games_played += 1
_announce_difficulty_step(tier_before, board_before)
HungerSystem.game_finished()
_board.animate_resolve(
```

## 5. The screens after

Once the animation ends (`_end_resolve`):

1. If the run ended at any ☠ step, the **run-over screen** opens and nothing below
   happens. (A death OUTSIDE a report — a potion, a pill off the haul, an event's
   bill — has no playback to wait for, so it waits for the player instead:
   `Overworld2._hold_death` puts up the **death card** (`DeathCard.gd`), or tells a
   pack piece's use screen it was fatal, and the run-over screen opens on Continue.)
2. The **end-of-game screen**. It opens on its **summary page** (the game's and
   the character's XP and what each was for, `ReportSummary`), which takes every
   rank-up reward held since the game was picked: the game's first, then the
   character's. With any, the summary offers **🛞 Rank-up rewards**, a wheel per
   reward in that order (`RankRewardPage`), each landing on what was already
   drawn, or **Skip**, which toasts them all the way they were toasted before the
   wheel. Then the haul: kill drops that had no square, chests, the boss warning,
   and *Go to Shop* at a game with a shop. The haul rolls 20 chests at most
   (`CHEST_BATCH`): more than that (a Sacred Bark stack banked 12,289 at once)
   stay banked and open a batch at a time once the haul has closed and the
   screens below have been raised. Autosave when it closes. A report with
   no haul screen (the run over, or nothing to show) toasts whatever was held
   instead.
3. The **Collapse** screen, Fracture 10's Amulet only.
4. **The bonus deal door**, if the deal chance came up — whether it is a Devil's
   or an Angel's is decided as it opens (`DealRooms.open_door`).
5. The **event** rolled at the report. A Devil Room out of the bag is also only a
   door until it opens, and may turn out to be the Angel Room.
6. The **shop**'s button, if the player opened a shop at this game.
7. **The next game**: the Optimal Path window, or the cards. Neither is drawn from
   the moment the game is handed in until the chain above has run
   (`Overworld2._after_report`, raised by `report` and lowered as
   `_open_pending_shop` starts), so nothing about the next pick shows through
   behind the playback, the haul or the event (the owner, 19 Dec 2026: it used to
   flicker up before the reward screen).

```order
scripts/redesign2/Overworld2.gd :: _end_resolve
_run_over_pending
_show_run_over()
_open_post_game()
```

```order
scripts/redesign2/Overworld2.gd :: _open_post_game
RankRewardQueue.release()
PostCombatScreen.open(
```

```order
scripts/redesign2/ReportSummary.gd :: setup
RankRewardQueue.take(owners)
open_rewards
```

```order
scripts/redesign2/ReportSummary.gd :: proceed
RankRewardQueue.tell(e)
continued.emit()
```

```order
scripts/redesign2/Overworld2.gd :: _on_post_game_finished
autosave()
CollapseScreen.open(
_open_pending_event()
```

```order
scripts/redesign2/Overworld2.gd :: _open_pending_event
if _pending_deal:
DealRooms.open_door(_deal_rng)
var ev: EventData2 = _pending_event
DealRooms.is_deal_event(ev)
_raise_event(ev, node)
```

```order
scripts/redesign2/Overworld2.gd :: _on_event_finished
_start_play_game(play_request)
_open_pending_event()
_open_pending_shop()
```

```order
scripts/redesign2/Overworld2.gd :: _open_pending_shop
_after_report = false
_render_choices()
_set_shop_here(gid)
_maybe_announce_boss()
```

## 6. The kill chain

Any hit on a body — a goal, the weapon, a bomb, a tile:

1. The damage is adjusted by the **body's statuses** (Marked doubles it).
2. Its own **Shield** eats the hit, if it has one. Stop.
3. **Health still above 0?** It survives. Stop.
4. **Off the board.** Then its stolen goods drop; then its **death abilities** in
   the order written (death tile, summon, Undying, corpse); then any **illusions**
   it made die too, each through this same chain. Chains stop 16 deep. Then the
   off-grid queue slides in.
5. **Chest points** are banked (a boss banks a boss chest), then **gold** →
   `gold_gained` → items, then the **shop bar** fills by one.
6. **Your item's death tile** is laid where it fell.
7. Signal `enemy_killed` → items (Charm of the Vampire).
8. Signal `enemy_defeated` → its loot lands on the square it fell on; the shop and
   the overlay hear it.

```order
scripts/autoload/GameLoop2.gd :: _damage_enemy
StatusData.apply_damage_mods(
enemy_shield(entry) > 0
int(entry["health"]) > 0
_take_off_board(idx)
_body_died(entry, fell)
```

```order
scripts/autoload/GameLoop2.gd :: _body_died
graveyard.append(
_drop_stolen(entry, fell)
MAX_CHAIN
entry_ops_at(entry, &"death")
"illusionist"
_admit_offgrid()
```

```order
scripts/autoload/GameLoop2.gd :: _defeat
boss_chests.append(
chest_points += worth
GameState.change_gold(coins)
ShopSystem.add_kill()
GameState.death_tile()
TriggerBus.enemy_killed.emit(
enemy_defeated.emit(enemy, fell)
```

## 7. The hit chain (an enemy hits you)

1. The **swing** is the body's damage with its Strength.
2. **Your statuses** adjust it (Marked doubles it).
3. **One shield stops the whole hit** — a Temporary Shield first, then a Shield.
   Piercing skips this.
4. The rest comes off **Health** → `health_lost` → items (Piggy Bank), *then*
   fragile items shatter.
5. **Health 0** → the run is over. ☠
5′. Signal `enemy_hit_you` → items, with the body that swung as the target
   (Ring of Frost's chance to Freeze it), whether shields took the hit or not.
6. Back on the body: **Bleed's coin flips** are rolled (each one that lands is
   1 Stun on it, never damage — the owner, 6 Dec 2026), then its attack-measured
   statuses wear off (§3, step a).
6′. **The ground it swung from** charges for the swing (a tile's `enemy_attacks`:
   Glass adds a Bleed). After the wear, so that stack is the NEXT swing's — a body
   fighting from glass carries one into every swing and never rolls two. The
   ground's tile first, then the one on top of it.
7. **Riders**, only if the hit got past every shield, in the order written:
   Devour, a status, a curse, destroyed loot, a drained stat, a theft.

```order
scripts/autoload/GameLoop2.gd :: _take_hit
StatusData.apply_damage_mods(
GameState.shields > 0
GameState.bonus_shields > 0
GameState.change_hp(-overflow, source)
_finish_run(false)
```

```order
scripts/autoload/GameState.gd :: _on_health_lost
fire_run_item_triggers("health_lost", ctx)
_destroy_fragile_items()
```

```order
scripts/autoload/GameLoop2.gd :: _attack_riders
int(hit.get("blocked", 0)) > 0
entry_ops_at(entry, &"hit")
```

8. **A body shoved into you by a full board** (§7.3a, `_crash_into_player`)
   swings the same way, and its swing is an attack (the owner, 6 Dec 2026:
   "pushes should also count as attacks"): steps 1–5′, then 6 and 6′, for each
   front body that swings. No riders (step 7) — a crash never had them.

```order
scripts/autoload/GameLoop2.gd :: _crash_into_player
_take_hit(enemy_damage(e), scratch)
_enemy_hit_you(int(body), hit)
_pay_recoil(e, scratch)
_wear_statuses(e, &"attack")
_fire_attack_cells(e)
```
