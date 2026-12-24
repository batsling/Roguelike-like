# Text pass: shorter text, more keywords

**Status:** planning (19 Dec 2026). This doc tracks the work section by section.
Tick a section off when its rewrite is in, its keywords are registered and its
tests pass.

## The goal

Find the places where the game shows a lot of text in one spot. For each one:

1. **Shorten it.** Cut repetition, cut rules the player already knows, and fix
   wording left over from the combat era ("the next combat" means nothing in a
   games-first build).
2. **Move repeated rules into KEYWORDS.** When the same rule is written out on
   several cards, write it once as a keyword. The card then names the keyword,
   and the keyword strip under the card explains it on hover (Slay the Spire
   style).

This covers player-facing text only: the workbook's live sheets, the in-game
manual and the strings the UI builds in code. Docs and code comments are a
out of scope (the owner, 19 Dec 2026).

## What is there today

### The keyword system

`scripts/ui/Keywords.gd` already draws a strip of chips under a piece of text
and explains each chip on hover. It has two limits:

- **It knows three kinds only:** statuses, tile effects and units. Rules such as
  Charge, Stun, Temporary Shield, Unmovable, Eternal, Ethereal, Overcharge,
  Upgrade and Frozen are not keywords. They are written out on every card that
  uses them, or explained only in the manual.
- **Only four screens attach the strip:** the Collection's item page
  (`Collection.gd`), `ItemDropModal.gd`, `ItemInfoCard.gd` and `LootUseModal.gd`.
  Enemy cards, the offering, the pack's hover, the shop, events and locations
  show no keywords.

### Where the text is (measured 19 Dec 2026)

Live sheets only. The drafts (`cardsnew`, `statusesnew`, `addons`, `addonsnew`,
`moves`, `bingo`, `gamestatuses`, `spells`, `mods`, `fish`) and the `*old`
sheets are read by no generator, so they are out of scope.

| where | rows | average length | longest | rows over 90 characters |
|---|---|---|---|---|
| `events`: Prompt (skipped) | 22 | 215 | 439 | 21 |
| `events`: Result 1–4 (skipped) | 19 / 20 / 10 / 4 | 112–178 | 403 | 35 |
| `mechanics`: Description | 3 | 198 | 263 | 3 |
| `statuses`: On Enemy / On Player | 8 | 130 / 87 | 244 | 9 |
| `tiles`: Description | 4 | 126 | 247 | 2 |
| `units`: Description | 5 | 120 | 184 | 5 |
| `abilities`: Description | 33 | 82 | 241 | 10 |
| `locations`: Description | 8 | 82 | 111 | 2 |
| `bags`: Description | 5 | 76 | 155 | 1 |
| `trinkets`: Description | 31 | 60 | 123 | 2 |
| `curses`: Description | 6 | 58 | 97 | 1 |
| `characters`: Description | 12 | 56 | 135 | 2 |
| `cards`: Description | 49 | 49 | 94 | 3 |
| `items`: Description | 90 | 48 | 127 | 5 |
| potions, wands, scrolls, pills | 47 | 30–44 | 90 | 0 |

In code:

| where | size |
|---|---|
| the in-game manual (cut 21 Dec 2026, see Section 7) | ~51,000 characters, 844 strings, 15 chapters |
| `scripts/redesign2/Overworld2.gd` (verb and button tooltips) | ~7,100 characters, 114 strings |
| `Collection.gd`, `SettingsModal.gd`, `BattlefieldView.gd`, `GameChoiceModal.gd`, `ReportChecklist.gd` | 1,500–3,100 each |
| about 25 other screens | under 1,500 each |

### Repeated phrases: the first keyword candidates

Counted across the live description columns:

| phrase | times | proposed keyword |
|---|---|---|
| "gain temporary shield" | 17 | **Temporary Shield** (and say once how long it lasts) |
| "until the end of the next combat" | 13 | fix the wording to "game", then decide if it needs a keyword |
| "at the start of combat" | 12 | **Start of game:** as a leading tag |
| "when this enemy attacks and deals damage" | 6 | **On hit:** as a leading tag |
| "you defeat an enemy" | 7 | **On kill:** as a leading tag |
| the frozen-body rules (1 Health, blocks the lane, push it once up to 3 squares, fire melts it) | written out in `statuses`, `tiles` and `units` | **Frozen** |
| Charge, Battery, overcharge | across items, wands and weapons | **Charge**, **Overcharge** |
| Unmovable, Eternal, Ethereal | manual only | curse keywords as chips |

**Stale wording:** 21 shipped `.tres` files still say "next combat" or "start of
combat": 7 trinkets, 6 potions, 4 items, 2 bags, 1 ability and 1 stats file.

## How each section is done

Every section follows the same steps:

1. **List.** Pull every row or string in the section into a before/after table
   with its length.
2. **Rewrite.** Propose the shorter text, with keywords named where they fit.
3. **Review.** The owner reads the table and approves or changes each row.
   Nothing is changed before this, not even plain wording fixes (the owner,
   19 Dec 2026).
4. **Apply.** Make the change upstream: sheet text goes through
   `tools/_xlsx_surgery.py` (never openpyxl) and is then regenerated; goal text
   is changed in `goals` only.
5. **Check.** Run `apply_goals_sheet.py --check`, `check_data_sync.py`, the
   section's test files, and the `verify` skill on one screen that shows the
   text.

Rewrites never change what a card DOES, only how it says it. When the text and
the code disagree, write that down as a finding instead of quietly fixing
either one.

## Sections

### Section 0: The keyword system itself (do this first)

Every later section needs this.

Done 20 Dec 2026. How it works is in `docs/games-first-redesign.md` §17.6.

- [x] A fourth kind in `Keywords.gd`: **rule keywords**, the owner's nine
      (Shield, Temporary Shield, Charge, Upgrade, Buff, Debuff, Unmovable,
      Eternal, Ethereal). Frozen is not one: "Frozen Body" is already a unit.
- [x] As data: the `keywords` sheet (Name, Also Matches, Text, Icon),
      `tools/generate_keyword_tres.py`, `data/keywords/`. The `mechanics`
      sheet stays for player mechanics (the owner, 19 Dec 2026).
- [x] The longest name wins: "Temporary Shield" no longer also shows "Shield".
- [x] Chips on 8 more fixed panels; on hover cards, small keyword cards appear
      below after a 3-second rest (the owner, 20 Dec 2026). Events are left out.
- [x] `test/test_keywords.gd`: every keyword is used by some content, none
      shares a word with a status, tile or unit, and the hover reveal works.
- [ ] TRIGGER tags ("On hit:", "On kill:", "Start of game:"): not built. Ask the
      owner again in Section 3, when the cards that would use them are rewritten.

### Section 1: Stale combat wording (quick win)

Done 20 Dec 2026: 32 cells in `items`, `trinkets`, `bags`, `potions` and
`abilities` (`tools/oneshots/_text_pass_combat_wording.py` has the swaps).

- [x] "At the start of combat" → "At the start of a game".
- [x] "After combat ends" / "At the end of combat" → "When you beat a game" (now "After each game" where the hook is `game_beaten`, see Section 4).
      All five run on `game_beaten`, so the text now says they pay only on a
      game you beat (the owner: easier to keep track of than escaping).
- [x] "until the end of the next combat" → "until the next game ends".
- [x] Fading and Undying count games, not combats.
- [ ] Not answered yet: `items`' Sorting category "Combat" (Censer, Ripple
      Basin), and `data/stats/` (deleted 21 Dec 2026: 13 combat-era files loaded into a list nothing read).

### Section 2: Statuses, tiles, units (most repeated rules)

Done 20 Dec 2026 (`tools/oneshots/_text_pass_tiles_units.py`), approved row by
row; Ice and Glass are in the owner's words.

- [x] `tiles`: 4 rows, and `units`: 5 rows. Sentences the hover already says
      (Health, what Fire does to it) were cut. The three poops say "Blocks the
      lane", and the Frozen Body says it works like a Poop and has Health.
- [x] RULE CHANGE (the owner): a pushed Frozen Body slides as far as it can, not
      up to 3 squares. `GameLoop2.push_frozen` / `frozen_push_reach`, the board's
      "Push" pill (was "Push 3"), the manual, `StatusData.FROZEN_NOTE`, the
      Freeze row's prose.
- [x] Status hovers (`StatusData.gd`): "On the board:" for "In combat:", "Only
      affects enemies.", Stun says what it does, Bleed's dice read "when it
      attacks, 50% chance to be Stunned 1 (rolled N times)".
- [ ] `statuses` sheet text: the quoted parts are goals, edited in `goals`, so
      they belong to Section 3.

### Section 3: Enemies: abilities and goals

Done 20 Dec 2026 (`tools/oneshots/_text_pass_abilities.py`), approved by the
owner with three changes of theirs.

- [x] `abilities`: 31 of 33 rows (Agile and Haste kept). Abilities that ride a
      hit open with the trigger tag **"On hit:"** (the owner said yes).
- [x] Five rows were broken on the card and are fixed: Bolster never named its
      status, Transformation Ritual showed "Xth", Drain and Theft showed the
      sheet's authoring list, Melee Ally Buff had no verb.
- [x] The card adapts to the sheet's numbers (the owner): `{one|many}` in a
      Description picks by X ("up to 1 tile"), and a tag argument reads as the
      thing itself ("summons 1 fly", the owner, not "1 fly tag"). Both in
      `AbilityData.describe`.
- [x] `AbilityData.needs_damage` reads the effect's `hit:` trigger, since the
      words "deals damage" it searched for are gone.
- [x] `goals`: 167 rows averaging 27 characters; nothing to shorten.
- [x] The owner, 21 Dec 2026: unlimited range reads just "Can attack from any
      range", and a tier argument says what it is ("summoning 1 random Medium
      difficulty enemy", `AbilityData.describe`).

### Section 4: Loot

Done in batches, one sheet at a time, each with its own table.

- [x] `trinkets` (31), 21 Dec 2026. Lines open with when they fire ("Start of
      game:", "When you gain Gold:", "When you lose Health:", "When you beat a
      game:"). `tools/oneshots/_text_pass_trinkets.py`. Food and Structure were
      keywords for a day and came out again (the owner: "adding more than is
      needed"; Bag Lunch is food that never charges, so one definition did not
      fit). A food says its own charge rule on its card instead.
- [x] **Luck shows in a chance** (the owner, 21 Dec 2026): a percent a piece
      really rolls reads as Luck makes it (`Stats.effective_chance`), green
      when that is better for you and red when worse — a bad roll (Candy Bag's
      Boss) is green going DOWN. The rolled percents come from the piece's
      effects, not its prose (`LootSystem.chance_favours`), so a discount or a
      Health threshold never moves. `LiveNumbers` CHANCE.
- [x] `items` (90), 21 Dec 2026: 52 lines in the same style; the rest were
      already short. New keyword **Fragile** ("Breaks the first time you take
      damage.") for the three items that are destroyed by damage.
      `tools/oneshots/_text_pass_items.py`.
- [x] **"After each game"** (the owner, 21 Dec 2026): Section 1 wrote "When you
      beat a game" on the pieces hung on `game_beaten`, which fires after every
      game seen through, won or lost. The rule stays; their ten lines say
      "After each game". "When you beat a game" is kept for `game_won`.
      `tools/oneshots/_text_pass_after_each_game.py`.
- [x] **Harvest** (the owner, 21 Dec 2026): the five foods that charge on a
      defeated enemy read "Harvest N: ...", and the keyword explains the rule
      once. Food and Structure show as plain tags on the card's type line.
      `tools/oneshots/_text_pass_harvest.py`.
- [x] `cards` (32 of 49), `bags` (4 of 5), `curses` (5 of 11), 21 Dec 2026.
      Furnace's rule changed with the words: it forges after EVERY game you
      beat (was every second). Alchemize reads "then identify it" and its
      potion stays completely random. Curses with no effect keep no line of
      their own; their keywords say it. The curse generator adds a full stop the
      sheet's line leaves off. `tools/oneshots/_text_pass_cards_bags_curses.py`
      (and a lesson in it: one `replace_cells` per sheet per session).
- [x] `potions`, `wands`, `scrolls`, `pills`, weapon passives, 21 Dec 2026
      (evolutions have no text). Typos: "Sheilds", "all everything", "Lose -2
      Health". "Until the next game ends" became a Temporary keyword for an
      afternoon, then the owner's own phrasing: **"Gain +5 Dexterity for 1
      game"**, the duration in the line and no keyword
      (`tools/oneshots/_text_pass_for_one_game.py`, which also gives Horse
      Amnesia 2 random curses: `add_curse random 2`).
      `tools/oneshots/_text_pass_consumables_weapons.py`.
- [x] Use the trigger tags from Section 0 and the Charge and Temporary Shield
      keywords. **Section 4 is done.**

### Section 5: Events (skipped)

The owner, 19 Dec 2026: leave events alone.

### Section 6: Places and people

- [x] Done 21 Dec 2026 (`tools/oneshots/_text_pass_places.py`): the 8 location lines and 3 mechanics, shortened. A location line marks its parts `[good]...[/good]` and `[bad]...[/bad]`, drawn green and red wherever it is shown (`LocationData.rich_description`; the plain `description` has the markers taken out by the generator). Characters (their quotes), players and achievements were already short and are unchanged. Was: `locations` (8), `characters` (12), `players` and `mechanics` (3, the
      longest is 263), `achievements` (11).

### Section 7: The in-game manual (cut)

- [x] **Cut, not shortened** (the owner, 21 Dec 2026: "I don't really like the
      in game manual at all, just cut it. Eventually I'll add a tutorial to
      replace it"). `HowToPlayText.gd`, `HowToPlayScreen.gd`,
      `HowToPlayMarkdown.gd`, the Extras button, the run menu's entry,
      `docs/rules.md` and `tools/dump_rules_doc.gd` are gone, with the tests
      that held them. The cards and their keywords are what a player reads.

### Section 8: UI strings in code

- [x] `Overworld2.gd`'s verb, chip, shop bar and button tooltips (batch 1,
      22 Dec 2026). The verbs drop "Click, then click…"; the Atlas's dead
      map tooltip is gone.
- [x] `BattlefieldView.gd`, `GameChoiceModal.gd`, `ReportChecklist.gd` (batch 2,
      22 Dec 2026). No "not a shortcut" on rifts. RULE CHANGE (the owner): a Push
      charge slides a frozen body as far as it can once its free push is spent.
- [x] `Collection.gd`, `SettingsModal.gd` (batch 3, 22 Dec 2026). No colour,
      bottle or material counts in the Collection notes (they go stale).
- [x] Batch 4 (22 Dec 2026): offering flags, boss notice, bag tab, inventory
      list, Push verb (now names frozen bodies), graveyard, map rift line,
      Customize, Custom Run seed, Radio, Profiles.
- [x] Batch 5 (22 Dec 2026): Freeze's frozen-body note (now names a Push
      charge), the enemy card's Push back, wall units, the golden pill, the
      charge and destroy pickers, the start picker, completed goals, Collapse.
      What is left is short labels and dev tools.

### After the pass (24 Dec 2026)

- [x] "colour" → "color" in the last two game strings (the owner).
- [x] The header and verb chips hover as cards with keywords (the owner):
      Health with the run's Shields, Gold, Hunger, the shop bar, Luck, Keys,
      Bash, Dash, Transmute, Scramble (`Overworld2._hover_card`, `HoverRow`).
- [x] Two keywords for run-page rules (the owner): **Pressure** and **Enemy
      Turn** (`tools/oneshots/_keywords_pressure_enemy_turn.py`). Their cards
      come up on the game card's pace line (`HoverCard.line`; the Optimal Path rows lost theirs on main the same week), the board's
      difficulty card (subtitle "Pressure: N per game") and the Lost a run
      button ("+1 Enemy Turn." and its spawn chance).

## Decisions

The owner, 19 Dec 2026:

1. `events` is left alone.
2. Rule keywords get a new `keywords` sheet.
3. Every change goes past the owner as a before/after table first.
4. Player-facing text only: no docs pass.

## Log

- 19 Dec 2026: plan written from a measurement of the live sheets and scripts;
  the owner's four decisions recorded.
- 20 Dec 2026: Section 0 built. Found on the way, for later sections: the
  owner's Charge text says "end of combat" (Section 1's wording), and
  "Structure" (Brick Wall and the other structures, `docs/loot-passives.md`
  §21) is a rule several trinkets name and a candidate keyword.
- 20 Dec 2026: Section 1 done; the Charge keyword now says "end of a game".
- 21 Dec 2026: Section 4, trinkets and items; Luck shown in every rolled
  chance on loot; Fragile keyword. Food and Structure keywords tried and taken
  back out.
