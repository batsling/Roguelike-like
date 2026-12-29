class_name Overworld2
extends Control

const ExitCleanup := preload("res://scripts/runtime/ExitCleanup.gd")

# Overworld2 — the games-first (2.0) overworld: a CLICK-TO-CHOOSE board that
# replaces the old walk-around-and-open-a-door overworld (docs/games-first-
# redesign.md §2 / §6 / §7). There is no walker and no doors: the player is shown
# the games reachable from where they are as cards (the game's COVER IMAGE with
# its NAME below), hovers a card to preview the goal-enemy that game would spawn,
# and clicks a card to travel there.
#
# It is a thin view over GameLoop2 + GameState (the same pattern as PlaySession2,
# which it supersedes as the real overworld panel): every action is a public
# method a headless test can call, and the whole UI refreshes on `loop_changed`.
#
# This file owns the RUN: the offering, the report step, the pack strip above the
# board, and the charges the combat verbs spend.
# Five pieces live next door. BattlefieldView (the board and its animation) and
# EnemyInfoCard (the click-to-inspect card) talk back through signals. PackStrip
# (the pack strip's tokens), ReportChecklist (the left column, in both its
# states) and OfferingCards (the cards you choose from, in both choosing phases)
# fill containers this page owns and call back through its public verbs.
#
# Difficulty gates (§7.1): the run's tier steps up every RunDifficulty.
# GAMES_PER_TIER games (RunDifficulty.tier_for), and the LAST game of each of
# those bands is a BOSS round — a "⚠ BOSS INCOMING" popup opens once
# (BossNoticeModal) and whichever game you pick spawns a boss. Two ordinary
# enemies then the boss that closes the band, at the band's own tier.

# Phases of one selection. START_SELECT is the one-off opening phase: before the
# run has a position, the player picks WHERE TO START from three games, each a
# different genre and each the same distance band from the amulet (RunGraph).
enum Phase { SELECT, PLAYING, OVER, START_SELECT }

# The normal offering is LIMITED (a subset of the reachable games) — Dash (§4) is
# the verb that bypasses it to reach any connected game. Kept small so the board
# reads at a glance; the amulet is always included when it's reachable so a win is
# never blocked by the cap.
#
# The base offering is THREE cards. Items / level-ups / future effects widen it by
# granting the "game_choices" stat (GameState.game_choice_bonus), so the visible
# count is always read through offer_count() rather than the constant.
const BASE_OFFER_COUNT := 3

# The hub rule. A well-connected game has far more neighbours than the offering
# can show, so the seeded subset can come up all dead ends — three games that each
# lead nowhere — and the run stalls at exactly the node that should have opened
# it up. When the player stands on a game with MORE THAN HUB_CONNECTIONS
# connections, at least one card is guaranteed to be a game with MORE THAN
# ONWARD_CONNECTIONS connections of its own, so there is always a way onward.
#
# Only hubs get the guarantee: at a small node, a thin offering is the honest
# shape of where you are, and forcing an onward card there would quietly override
# the route the graph actually has.
const HUB_CONNECTIONS := 20
const ONWARD_CONNECTIONS := 2

# Beating a game you have ALREADY beaten this run pays a Dash charge (§4's "total
# select" verb). Revisiting is a real routing option — a node's offering is drawn
# from its neighbours, so a cleared game comes back around — and this is what
# makes doubling back worth considering instead of strictly worse. The offering
# labels those cards up-front so the bonus is a choice, not a surprise.
const REPEAT_BEAT_DASH := 1

# The Dash verb's colour, shared by its hint, its offering label, and the
# repeat-beat announcement so all three read as the same mechanic.
const DASH_BLUE := Color(0.5, 0.85, 1.0)
# The Bash verb's, on the same rule and for the same reason it matters more now:
# arming a Bash colours THREE things at once — its chip, the prompt above the
# offering, and the frame of every card that has become a target — and three
# near-oranges would read as three mechanics. It is deliberately not UITheme.DANGER,
# which the page spends on damage and on the run ending; a bash is destruction you
# chose. It was written out as a literal in eight places before it had a name.
const BASH_ORANGE := Color(1.0, 0.72, 0.4)
# The clover's own green — deliberately not the shop's, which is a place you can
# walk into, where this is a property of every roll.
const LUCK_GREEN := Color(0.55, 0.9, 0.55)

# Shields — the armour the game in play granted (§3). One steel-blue used by the HUD
# count, the attempt strip, and the pips on the board.
const SHIELD_BLUE := Color(0.62, 0.78, 0.95)

# The currency and shop colours live on UITheme (COIN_GOLD / SHOP_GREEN, §14) —
# the shop modal and the game popup need them too, and a modal reaching back into
# the screen that mounted it for a constant is a dependency cycle.

# The current offering. Each entry:
#   {"game": GameData, "enemy": GoalEnemyData, "boss": bool, "amulet": bool,
#    "repeat": bool}
# The enemy is rolled up-front so the hover preview and the enemy that actually
# spawns on click are the SAME roll. `repeat` marks a game already played this
# run — beating it again grants a Dash (REPEAT_BEAT_DASH).
var _choices: Array = []
# The opening choose-your-start offering (Phase.START_SELECT). Each entry:
#   {"game": GameData, "type": int, "path_len": int, "in_window": bool,
#    "enemy": GoalEnemyData}
# Rolled once by RunGraph at run start: three games of three different types, each
# MIN_PATH_LENGTH..MAX_PATH_LENGTH games from the (hidden) amulet. Cleared the
# moment a start is chosen.
var _start_options: Array = []
# The route floor (§19.3) that panel was held to — RunGraph's "floor": the raised
# RIFT_FLOOR when rifts are on and the Amulet can field its genres there, else
# ROUTE_SLACK_FLOOR. Which floor a panel was built at decides which starts it
# could have offered, so it is kept with the panel it describes.
var _start_floor: int = RunGraph.ROUTE_SLACK_FLOOR
# The goal-enemy standing behind each offered SLOT, so bashing or transmuting one
# card doesn't silently re-roll the enemies behind the others. Keyed
# "<slot id>><game id>" (a transmuted slot plays a different game, so it earns a
# fresh roll) and wiped whenever the offering itself is re-drawn — a move, a
# scramble, or a difficulty-tier change (see _build_choices).
var _slot_enemies: Dictionary = {}
var _slot_enemy_key: String = ""
# Retired with §19.6's capstone: there is no such thing as a boss ROUND any more.
# The offering deals no bosses, so nothing about the cards depends on it; what
# replaced it is `_boss_due_next`, a question about the next SPAWN. The saved
# view-state key is still read so a run written before this loads without
# complaining, and is no longer written.
var _phase: int = Phase.SELECT
var _chosen: Dictionary = {}          # the choice being played (Phase.PLAYING)
# Scramble (§4) reroll counter. The offering is drawn in a STABLE position-seeded
# order so bashing one card doesn't reshuffle the rest; this salt is what a
# scramble changes, re-drawing which games fill the slots (and, through
# _build_choices, the enemies behind them).
var _scramble_salt: int = 0
# RIFT KEY CARDS on the table (docs/rifts-design.md §8): rift game id -> the game
# its rift leads to. Rebuilt with the offering; read by steps_to_amulet so a card
# for a rift that is not laid yet still quotes its real distance.
var _key_cards: Dictionary = {}
# Rift games Transmute turned away from THIS offering, and the seed they belong
# to: a Scramble or a move deals a fresh table and forgets them.
var _key_skip: Dictionary = {}
var _key_skip_seed: String = ""
# Whether the table on show was dealt holding a key. Holding one is what decides
# whether the empty slots carry rift cards, so a key gained or spent while the
# offering is up re-deals it (`_refresh`).
var _dealt_with_keys: bool = false
# How many times the player has ARRIVED at each game this run (game id -> count),
# counted off GameState.current_game_changed. It salts the offering draw, so
# coming back to a game you've already stood on offers a DIFFERENT set of its
# neighbours rather than replaying the same three cards (see _offer_seed).
var _visits: Dictionary = {}
# BFS distances from the Amulet over the map AS IT STANDS (no step through a
# bashed game), rebuilt with the offering and after a bash (see
# _rebuild_amulet_distances). What every card's route badge is read off.
var _amulet_dist: Dictionary = {}
var _amulet_dist_bashes: int = -1
# True between a report and the end of the board's playback of it: the run has
# already moved on, but the screen is still showing how (see _hold_for_resolve).
# A lost run's enemy turn (§3) raises it too — it is the same playback — which is
# what `_attempt_resolve` below distinguishes.
var _resolving: bool = false
# FROM A REPORT TO THE END OF WHAT IT OWES: up the moment a game is handed in,
# down once the haul, the Collapse, a deal door, the event and the shop have all
# had their turn (`_open_pending_shop`). The Optimal Path waits for it (the owner,
# 19 Dec 2026: it "flickers before showing the reward screen" — the page is back
# on the offering the moment the report lands, and `_end_resolve` repaints it
# before the haul screen is open). Rewards first, then the event, then the next game.
var _after_report: bool = false
# …and true when the playback in flight is a TICK'S turn rather than a report's.
# The two end differently: a report hands the screen on to the haul, an event, a
# shop; a tick has none of those behind it and simply gives the board back.
var _attempt_resolve: bool = false
# An end-of-run screen owed to the player, held back until the board has finished
# playing the resolve that ended the run.
var _run_over_pending: bool = false
# An item picked up WHILE the board was playing a resolve back: the repaint it
# asked for is owed, and paid at _end_resolve rather than over the animation.
var _board_dirty: bool = false
# The event waiting to open once the board has finished playing its resolve back.
# An event fires AFTER the game at its node is played (docs/event-sheet-authoring.md
# §1) and the board is mid-animation at that moment, so it queues here the way the
# run-over screen does rather than opening over a moving battlefield.
var _pending_event: EventData2 = null
# The node that event was rolled for, so opening it can SPEND that node — one
# event per game, however many times the run walks back through it.
var _pending_event_node: StringName = &""
# THE BONUS DEAL ROOM (DealRooms): the deal chance came up after a clean game —
# Batsaac's after any, anyone else's relic chance after a difficulty up — so a
# Devil or Angel Room's door opens BEFORE the game's own event, which stays queued
# behind it in `_pending_event`.
var _pending_deal: bool = false
var _deal_rng := RandomNumberGenerator.new()
# Checklist bindings for the event-goal section. ReportChecklist owns them; this
# is a read-only view under the name the tests reach for.
var _event_goal_checks: Array:
	get: return _checklist.event_goal_checks if _checklist != null else []
# The header's always-visible Health readout (see _build_health_chip).
var _health_chip: Label = null
# The panel round Health and the run's Shields: their one hover card hangs off it.
var _health_wrap: HoverPanel = null
# The shields that stay, beside Health in the same chip: the sprite and its count
# (see _paint_health_chip). Both hidden while the pool is empty.
var _shield_chip: Label = null
var _shield_chip_art: TextureRect = null
var _gold_chip: Label = null
# The shop bar (§19.10), right of the purse: how close the next shop is, and the
# button that opens one once it is full.
var _shop_bar_chip: Button = null
var _shop_bar_fill: ProgressBar = null
# The character's token, immediately left of Health (see _build_character_chip),
# and the frame around it — held so the pair can be hidden together when the
# character has no art to draw.
var _character_chip: TextureRect = null
# The PLAYER's token, just left of the character's (docs/players-design.md §6).
# Hidden for a player with no art (the basic player).
var _player_chip: TextureRect = null
var _character_wrap: Control = null
# The character's LEVEL, in the same chip as the token ("Lv. 1"). See
# _build_character_chip for why it rides the header rather than a panel.
var _fracture_chip: Label = null
# What the Collapse just changed, [{node, from, to}], until its screen has shown it.
var _collapse_changes: Array = []
var _level_chip: Label = null
# HUNGER (docs/players-design.md §4), beside the token: the bar, and the Eat
# button that lights the food in the pack. Both hidden for a player without it.
var _hunger_chip: HBoxContainer = null
var _hunger_pips: Array[TextureRect] = []
var _eat_btn: Button = null
# BATSAAC'S DEAL CHANCE (DealRooms), beside the Hunger pips: the Devil Room's mark
# and its odds, the Angel Room's and its, the way Repentance's HUD shows them.
var _deal_chip: HBoxContainer = null
var _deal_devil_lbl: Label = null
var _deal_angel_lbl: Label = null
# The road walked, across the top of the page. Rebuilt on every refresh — it is a
# handful of TextureRects and the run only moves a few dozen times.
var _route_strip: HBoxContainer = null
# The header row itself, and the layer it floats on. Health / Gold / the road /
# the title / the menu, pinned to the top of the SCREEN rather than of the page —
# see _mount_header.
var _header: HBoxContainer = null
# The header's Map button, left of the menu — the one way to read the road from
# inside a game (see _build_map_button). Held so a test can press it.
var _header_map_btn: Button = null
# …and the History button beside it, with the screen it opens (RunLogScreen).
var _header_history_btn: Button = null
var _header_radio_btn: Button = null
var _radio_screen: Node = null
var _history_screen = null
var _header_bar: PanelContainer = null
var _header_layer: CanvasLayer = null
# The transient-toast stack, held so it can be pushed clear of the header bar.
var _toasts: Control = null
# A `play_game` detour in flight (docs/event-sheet-authoring.md §10). The node to
# offer a way back to, and the payload that lands when the detour game is beaten.
var _play_return_to: StringName = &""
var _play_payload: Array = []
var _play_payload_text: String = ""
# The far side of that detour, when the run is standing on it: the game "head
# back" would return to, or &"" when nothing is being asked. While it is set the
# offering is showing TWO DESTINATION CARDS rather than an offering (see
# _build_return_choices), and every verb that redraws the offering is held.
var _return_choice: StringName = &""
# A detour whose stay-or-return question is owed once the board (and the event /
# shop the game may also have owed) has finished. The question is asked on the
# offering itself, so it has to wait for the same queue everything else does.
var _pending_detour: bool = false
# …and whether that detour's game was actually beaten, since the payout only
# lands on a game played to a verdict (an escape walks away from it).
var _detour_beaten: bool = false
var _event_modal = null
# The node whose shop is owed to the player once the board stops moving
# (§14, §19.10).
# Set on the same terms an event is — the game at this node was played through
# and not escaped — because a shop and an event are the same kind of thing:
# what was waiting at the node, paid after the game rather than before it.
# &"" when nothing is owed.
var _pending_shop: StringName = &""
# The node the run is STANDING at with its shop open for business, &"" when
# none (§14.4): set once the node's game is beaten, cleared when the run travels
# on. While it is set the 🛒 Shop button on the offering's heading is up, and
# pressing it opens the shop as a pop-up (ShopModal2). Nothing opens it by itself.
var _shop_here: StringName = &""
# The pop-up, while it is open. Untyped and loaded by path: it is a screen the page
# only opens on demand (see SHOP_MODAL_SCRIPT).
var _shop_modal = null
var _shop_btn: Button = null
# The haul screen's exit said "Go to Shop", so the shop opens when it closes —
# the player pressed the button that promised it.
var _shop_from_haul: bool = false
# Whether this arrival has walked into the shop yet. `shop_entered` (Chaos the
# Clown) is the moment of walking in, once an arrival, not once per opening.
var _shop_entered_here: bool = false
# The machines standing at this game, in the same space and on the same terms
# (docs/object-sheet-authoring.md). Only ever mounted for objects spawned OUTSIDE
# an event — an event draws its own inside its modal, because the room the
# machines are in is the thing the event is.
var _object_panel: ObjectPanel2 = null
var _run_over_won: bool = false
var _run_over_screen = null
# THE SCREEN A GAME ENDS ON (PostCombatScreen), and the report it is about. The
# haul used to arrive as a queue of modals over an animating board and then an
# event on top of that; it is one screen now, opened once the playback has landed
# (_open_post_game). `_post_snapshot` is what `report` recorded on the way past —
# empty at every other moment, which is also how _end_resolve tells a report's
# animation from any other.
#
# THE TWO OF THEM ALSO HOLD THE NEXT OFFERING BACK (_refresh_stage). The cards are
# built at the report and shown when the player walks off the haul, and between
# them these cover that whole stretch: `_post_snapshot` from the report landing
# until the screen stands up, `_post_screen` from there until it is dismissed.
# That is why `_open_post_game` hands over rather than clearing on the way in —
# a moment with neither set is a moment something could deal the cards into.
var _post_snapshot: Dictionary = {}
var _post_screen: PostCombatScreen = null
var _rng := RandomNumberGenerator.new()

# --- UI nodes (built in code) --------------------------------------------
# The verbs that are spent CHOOSING, as chips under the offering they act on.
# (The board's own verbs need no row of their own: BattlefieldView's toolbar
# buttons already read "➠ 1" / "✸ 3", and its pressure bar ends in
# the run's tier.)
var _select_stats: HFlowContainer
# The open READING CARD, or null — an ItemInfoCard (a relic), which is the only
# kind left: loot is read from its hover and its Use screen and no longer opens a
# card of its own. Typed as Control because what this field needs of a card is a
# shape (`close`, `closed`) rather than a base class.
var _item_card: Control = null
var _banner: Label
# The boss round announces itself as a POPUP (BossNoticeModal), not as a strip
# above the offering — see that file for why. This remembers which round has
# already been announced (`GameState.games_played` at the time), so the notice
# opens once when the round arrives rather than on every repaint of it.
var _boss_notice_for: int = -1
var _boss_notice = null
var _preview: RichTextLabel
var _preview_art: TextureRect       # the hovered card's enemy, beside the line
var _choices_row: HFlowContainer
var _offering: OfferingCards = null
var _play_panel: VBoxContainer
var _now_playing: RichTextLabel
var _now_playing_cover: TextureRect # the chosen game's cover, beside it
# THE SPLIT PANEL (RunTimer): the run as a list of games with their times, the one
# in play at the bottom and still moving, and the run's total under a rule. See
# _build_split_panel.
var _split_panel: Control = null
# THE TIMER IS OFF THE PAGE FOR NOW (the owner, 12 Nov 2026: "let's get rid of the
# timer mechanic for now"). The strip — the clock, its pause button and the splits
# list — is still built and still works; this is the one switch that shows it.
# RunTimer itself keeps counting: Camp reads it, a save carries it, and the OBS
# overlay's clock is a browser source the streamer adds or leaves out.
var timer_on_page: bool = false
# The now-playing cover, as a share of an offering card's: the height of the Lost
# a run strip beside it.
# 0.5, up from 0.36 (the owner, 18 Nov 2026: "make the game image a little
# bigger and put the play button to the right of the image").
const NOW_PLAYING_COVER_SCALE := 0.5
var _splits_popup: Control = null
var _split_rows: VBoxContainer = null    # one row per game, plus its tries
var _split_total: Label = null           # the run's own line
var _split_pause_btn: Button = null
# What the strip last drew the clock as: 1 paused, 0 running, -1 not drawn yet —
# reset whenever the strip is built, so a new strip always paints once (see
# _refresh_split_panel).
var _split_paused_shown: int = -1
var _launch_row: HBoxContainer
var _verify_box: ChecklistFlow      # clean checklist: goal + level-up + follower goals
var _verify_scroll: ScrollContainer  # _verify_box's frame, capped by _fit_checklist
var _fit_checklist_queued: bool = false
# The least the checklist is ever squeezed to, however little room the page has:
# about two rows. Below it the cap stops helping — a checklist you have to scroll
# a row at a time is worse than a page that scrolls — so past this the page is
# allowed to grow instead.
const CHECKLIST_FLOOR := 110.0
# The checklist itself — both states of the left column, and the row-to-body
# pairing (ReportChecklist). Built in _build_ui, once the two containers it fills
# exist. Everything below is a READ-ONLY VIEW of the state it owns, kept on the
# page under the names the rest of this file and the tests already use: the tests
# read these and then tick the CheckBoxes they point at, which is what a player
# does to the same objects.
var _checklist: ReportChecklist = null
var _fulfil_checks: Array:          # [{check: CheckBox, instance: int}]
	get: return _checklist.fulfil_checks if _checklist != null else []
# Statuses 2.0 (§13) on the report checklist. `_status_goal_checks` are the
# player's own BUFF goals — extra rows that pay when ticked, plus the `demand` rows
# that BITE when they are not; `_bonus_checks` are the OPTIONAL bonus objectives an
# enemy's `bonus` side hangs off it; `_instead_checks` are the "or instead" rows a
# burned enemy grows, each a second way to clear that body. All three are read into
# beat_game's `claims` on report; the required clauses (enemy buffs, player
# clauses) need no boxes of their own because they are folded into the goal line.
var _status_goal_checks: Array:     # [{check: CheckBox, status: StringName}]
	get: return _checklist.status_goal_checks if _checklist != null else []
var _bonus_checks: Array:           # [{check: CheckBox, instance: int, status: StringName}]
	get: return _checklist.bonus_checks if _checklist != null else []
var _instead_checks: Array:         # [{check: CheckBox, instance: int, status: StringName}]
	get: return _checklist.instead_checks if _checklist != null else []
var _levelup_check: CheckBox:       # null when the character has no level-up
	get: return _checklist.levelup_check if _checklist != null else null
# Checklist row -> board body (see _bind_row_to_body). `_row_paints` is instance
# -> the paint callables of every row written about that body; `_lit_instances`
# is what is lit right now, from whichever end the mouse is on.
var _row_paints: Dictionary:
	get: return _checklist.row_paints if _checklist != null else {}
var _lit_instances: Dictionary:
	get: return _checklist.lit_instances if _checklist != null else {}
var _dash_mode: bool = false        # Dash (§4): offer ANY connected game
# Was the game in hand reached BY a Dash? Read by report() so the return-trip
# Dash is not silently cancelled by the charge that paid for the trip.
var _dashed_here: bool = false

# --- the Dash panel's own search, filter and sort ---------------------------
#
# ALL OF IT IS `DashFilterBar`'S, AND THE PAGE ONLY PUBLISHES IT
# (docs/performance-backlog.md §1). The class owns the three filter values, the
# bar and its widgets; these names stay here because `test_overworld2.gd` reaches
# for them, and they read straight through.
#
# All three values are DASH-ONLY and reset every time a Dash is opened (see
# `dash`). A filter that outlived the panel would be a silently shortened offering
# the next time round, which is the one thing an offering must never be.
var _dash: DashFilterBar = null
# These three need SETTERS as well as getters: the tests drive the panel by
# assigning them rather than by typing into the box.
var _dash_search: String:
	get: return _dash.search if _dash != null else ""
	set(value):
		if _dash != null:
			_dash.search = value
# &"name" (A-Z, the default), &"distance" (fewest steps left to the Amulet
# first) or &"year". Distance is the one this panel exists for: every dash target
# is one hop away, so "how far away" can only mean how far the AMULET still is
# from it, which is the number the whole run is counting down.
var _dash_sort: StringName:
	get: return _dash.sort if _dash != null else &"name"
	set(value):
		if _dash != null:
			_dash.sort = value
# A GameData.GameType, or -1 for every type.
var _dash_type: int:
	get: return _dash.type_filter if _dash != null else -1
	set(value):
		if _dash != null:
			_dash.type_filter = value

# --- the armed verb (§4) ----------------------------------------------------
#
# &"bash", &"transmute", or &"" for none.
#
# Bash and Transmute both need a TARGET — one specific card out of the offering —
# and for a long time that was the reason they had no button. The chips under the
# offering counted the charges and their tooltips pointed at the card's own popup:
# "spent from a game's card: click one and press Bash". Two problems with that.
# The player had to already know the verb existed to go looking for it, since the
# chip they were reading was not pressable; and the popup it sent them to is the
# screen for deciding whether to TRAVEL somewhere, which then had two destructive
# buttons beside the Travel one on every single opening.
#
# Dash already solved the shape of this: press the chip, the offering changes to
# say what it is now asking, click a card, the charge is spent. So Bash and
# Transmute arm the same way — the difference being that they leave the offering
# exactly as it is (they act ON these cards rather than replacing them with a
# wider set), and a click that would have opened a card fires the verb instead.
#
# One at a time, and never alongside a Dash: they are three answers to the same
# question, and arming any of them disarms the others (see `_arm_verb`).
var _armed_verb: StringName = &""

# --- repaint guards ---------------------------------------------------------
#
# THREE SECTIONS OF THE PAGE ARE REBUILT FROM SCRATCH ON EVERY LOOP SIGNAL, and
# GameLoop2 emits 23 of those, several of them inside one resolve. "Rebuilt"
# means _clear() and a fresh set of Controls — and a fresh Control carrying one
# of the verb glyphs costs about 2 ms to shape on its own. The project ships no
# font file, so ⛏ ⚡ ⚗ 🎲 🍀 miss Godot's built-in one and every new Label runs
# the system fallback search again: measured, five verb chips are 10.9 ms against
# 0.6 ms for the same five chips in plain ASCII. That was most of a 19 ms
# _refresh, on a page whose whole budget is one 60fps frame.
#
# So each of the three keeps a SIGNATURE of what it last drew and returns early
# when it would only draw the same thing again. The signature is derived from the
# very values the rebuild reads, which is what makes this safe: "unchanged"
# cannot mean anything except unchanged.
#
# WHY NOT SPLIT THE SIGNAL, which is what docs/performance-backlog.md proposed.
# A split decides per EMIT SITE which parts of the page need repainting, so it
# has to be re-judged every time an emit site is added, and forgetting one leaves
# a strip quietly showing a number that has moved — which is exactly the bug the
# comment on _refresh_stats records (a HUD strip repainting while the board
# waited, so a Hollow Heart off a kill-drop raised Max Health with nothing on
# screen saying so). A signature cannot rot that way: a new emit site still
# reaches every section, and every section still asks the same question about its
# own inputs.
#
# The one way this DOES go wrong is another function writing into the same
# container, leaving a signature that describes content which is no longer there.
# There are two such cases and both invalidate by hand: _refresh clears
# _controls_row itself on the start panel, and _populate_play_panel takes over
# the checklist box during the report step.
var _select_stats_sig: String = ""
var _controls_sig: String = ""
# The third signature lives with the section it guards, in ReportChecklist.

var _controls_row: HBoxContainer
# The Dash panel's search / filter / sort bar, and the widgets on it. Empty and
# hidden outside dash mode. All four are `DashFilterBar`'s and read through, like
# the three filter values above; nothing outside the class rebinds them.
var _dash_bar: HFlowContainer:
	get: return _dash.bar if _dash != null else null
var _dash_search_box: LineEdit:
	get: return _dash.search_box if _dash != null else null
var _dash_count_label: Label:
	get: return _dash.count_label if _dash != null else null
var _dash_sort_buttons: Array:
	get: return _dash.sort_buttons if _dash != null else []
# The offering half of the page (heading, verbs, cards, hover preview) — hidden
# once a game is in play, which is what frees the room for the stage below.
var _select_box: VBoxContainer
# Its heading, which says which question the cards below are asking: where to
# start the run (START_SELECT) or where to travel next (SELECT).
var _select_head: Label
# The Optimal Path button at the other end of its line (_fit_select_head).
var _select_head_btn: Button
# THE OFFERING IS THE OPTIMAL PATH (the owner, 17 Dec 2026). While a game is being
# chosen, the Optimal Path opens by itself as a window over the page, in place of
# the three cards, which are gone; behind it the left column is the goals
# checklist as it always was ("The optimal path should still be a popup, behind
# it should still be the checklist as if that section didn't change"). Its own
# Close (or Hide in the heading) puts it away for this offering; → Optimal Path
# brings it back. Only the stay-or-return pair (§10), which is not a routing
# choice, is still drawn as cards.
var _offer_path: Control = null          # the window, while it is up
var _offer_path_hidden: bool = false     # the player put it away
var _offer_path_sig: String = ""         # what it was built for (see _render_offer_path)
var _offer_path_for: String = ""         # which offering the Hide was for
var _hover_row: Control = null           # the cards' hover line, which goes with them
# What holds the title in from the button's side when the line is short.
var _select_head_box: MarginContainer
# The STAGE, two columns wide: the report checklist on the left, and on the right
# the board with the pack strip (the carried items) above it.
var _left_col: VBoxContainer
var _right_col: VBoxContainer
var _report_panel: PanelContainer    # frames the checklist half (left)
var _stage_panel: PanelContainer     # frames the board (right, under the pack strip)
var _inv_wrap: PanelContainer        # the carried items, in a strip above the board
# The page's ScrollContainer. The stage is taller than a screen with the board on
# top, so picking a game scrolls the report half into reach (the board is a scroll
# up from there) and reporting scrolls back to the offering.
var _scroll: ScrollContainer
# The offering — the cards for both choosing phases and the hover line under
# them (OfferingCards). Built in _build_ui, once the three containers it fills
# exist. It also owns the hovered card's shield grant, which only its own hover
# line reads.
# Attempt tracker (§3) — the runs of the game in play you have lost.
var _attempt_count: Label
var _attempt_btn: Button
var _escape_btn: Button           # always up; darkened until can_escape() opens it
var _escape_hint: Label           # the small line under it: what would open it
# The parts of the checklist panel that need a game in hand: the now-playing row,
# the attempt strip and the Completed Game button. Hidden while you're choosing,
# where the panel is the standing-goals list instead.
var _np_box: VBoxContainer
var _attempt_wrap: Control
var _done_btn: Button
var _report_row: HBoxContainer   # Completed Game and Escape, side by side
# The board itself (§grid): the player on the left, a grid_cols() x grid_rows() grid on
# the right where enemies close in one column per game beaten (MMBN-style). It's a
# BattlefieldView — a view over GameLoop2 that reports Push / Bomb / inspect back
# here, since this screen owns the charges and the run.
var _board: BattlefieldView
var _info_popup: EnemyInfoCard      # the click-to-inspect enemy card (null when closed)
var _full_inventory    # the open full-inventory screen, or null
var _completed_popup  # the open ✓ Completed panel, or null
var _choice_modal: GameChoiceModal = null   # the open offered-game popup, or null
var _start_picker: StartPicker = null       # the opening choose-a-road screen, or null
# The open route map and the star chart under it, when there is one. Held so the
# run can close what it opened — see _dismiss_route_map.
var _route_map = null
var _route_atlas = null
var _log: RichTextLabel
# The pack strip above the grid: one small token per carried item (§4/§8).
# The page owns the container; PackStrip fills it (see _refresh_items).
var _items_box: HFlowContainer
var _pack: PackStrip = null
# The loot window (§4.3): its toggle sits at the end of the pack's row, and the
# 3x3 grid it opens FLOATS OVER THE LEFT COLUMN rather than dropping under the
# toggle. Opening it used to grow the pack panel downward, which pushed the board
# and re-flowed the right column every time the player looked at what they were
# carrying. `_loot_panel` is the mounted overlay, or null while it is shut.
var _loot_toggle_box: HBoxContainer
var _loot_panel: Control = null
var _loot_window: LootWindow = null
# The board rect the overlay was last placed against, so the frame hook can tell
# "the page moved" from "nothing happened" without re-placing every frame.
var _loot_anchor_rect: Rect2 = Rect2()
# EVERYTHING BELOW IS THE DROP QUEUE'S, AND THE PAGE ONLY PUBLISHES IT.
# `DropQueue` owns the queue, the modal in front of it and the drag pack
# (docs/performance-backlog.md §1); these three names stay here because the tests
# and the rest of the page reach for them, and they read straight through.
#
# What the run still owes the player an answer about — one modal at a time, in the
# order it landed (§8, DropQueue.pump). `_drop_modal` is the one in front of them
# right now, or null when nothing is being asked.
#
# Two shapes ride this queue, because a report pays two different things (§8.2):
#   {items: Array[ItemData]} — one CHEST, of which the player takes at most one.
#     A Small chest is a list of one, which is why the single-item shorthand
#     {item: ItemData} is still accepted (see _drop_items). Chests come from the
#     report now (the win, plus what was killed), not off individual bodies.
#   {loot: Array[Dictionary]}  — a handful of LOOT, each piece taken, used or
#     binned on its own terms. The pieces the bodies dropped on the floor, the
#     game's own payout, and anything a relic granted.
var _drops: DropQueue = null
# Read-only: every caller appends to, clears or walks the array, and none of them
# rebinds the name — checked before this became a property, because a getter-only
# one cannot be assigned to.
var _drop_queue: Array:
	get: return _drops.queue if _drops != null else []
# This one needs the SETTER too. Unlike the other two, the tests stand a modal up
# by hand and take it down again (`_ui._drop_modal = modal`), which a getter-only
# property would silently refuse.
var _drop_modal: Node:
	get: return _drops.modal if _drops != null else null
	set(value):
		if _drops != null:
			_drops.modal = value
# The pack, mounted to the LEFT of the board for the length of a drag off the
# battlefield floor and nowhere near the page's layout (§8.2). Null the rest of
# the time, which is almost all of it — see `_notification`.
var _drag_pack: DragPackPanel:
	get: return _drops.drag_pack if _drops != null else null
var _reward_open: bool = false      # a RewardScreen is currently showing
# A drop screen the PAGE opened, outside the queue: the chests' screen
# (`_redeem_pending_chests`) and the Camp's draft. Asked for through
# `_drop_screen()`, with the queue's own, wherever "is a drop screen up?" matters.
var _side_drop: Node = null

# The drop screen in front of the page, whoever opened it. Every check of
# "is a drop screen up?" asked `_drop_modal` alone, which only the queue sets: a
# Scroll of Identify read from the chests' screen's pack started its pick in the
# page's pack, under that screen's backdrop, where it could be neither seen nor
# clicked (the test bot, session VH, 10 Dec 2026) — what the owner met on the
# "You are cursed" screen on 15 Nov, in the one place that fix did not reach.
func _drop_screen() -> Node:
	if _drop_modal != null and is_instance_valid(_drop_modal):
		return _drop_modal
	if _side_drop != null and is_instance_valid(_side_drop):
		return _side_drop
	return null
# The game most recently reported on. Rating is OPT-IN and never pops itself up
# (see _prompt_rating); the ★ Rate buttons live on the haul screen and on the
# card a game opens (GameChoiceModal).
var _last_played_game: GameData = null

# THE DROP QUEUE IS BUILT IN `_init`, NOT `_build_ui`, unlike the page's other
# three extracted pieces. Those fill a container and cannot exist before there is
# one; this one holds state the page publishes as `_drop_queue`, `_drop_modal` and
# `_drag_pack`, and a test that reaches for one of those before `_ready` has run
# would otherwise be reading through a null.
func _init() -> void:
	_drops = DropQueue.new(self)
	# Same reason as the drop queue: it holds state the page publishes under names
	# with SETTERS (`_dash_search`, `_dash_sort`, `_dash_type`), and a test that
	# assigned one of those before `_ready` had run would otherwise write through a
	# null and be silently dropped. Its BAR is still mounted in `_build_ui`.
	_dash = DashFilterBar.new(self)

func _ready() -> void:
	# A PLACEHOLDER STREAM, not the run's. Whichever way this page is about to be
	# used replaces it: `start_run` seeds it from `GameState.run_seed` (so the run's
	# seed deals the map), and `restore_view_state` puts back the exact position a
	# save recorded. This only covers the gap between the two — a page mounted and
	# poked at without either, which is a test rather than a run.
	_rng.randomize()
	_deal_rng.randomize()
	_build_ui()
	# The board-peek's per-frame check (see "the board off the board").
	get_tree().process_frame.connect(_tick_board_peek)
	if not GameLoop2.loop_changed.is_connected(_on_loop_changed):
		GameLoop2.loop_changed.connect(_on_loop_changed)
	if not GameLoop2.run_lost.is_connected(_on_run_lost):
		GameLoop2.run_lost.connect(_on_run_lost)
	if not GameLoop2.run_won.is_connected(_on_run_won):
		GameLoop2.run_won.connect(_on_run_won)
	# A ticked attempt animates on the board: a pip pops, or the hero takes the hit
	# once the shields are gone (§3).
	if not GameLoop2.attempt_logged.is_connected(_on_attempt_logged):
		GameLoop2.attempt_logged.connect(_on_attempt_logged)
	# XP landing mid-game slides the rank bars up from the corner (XpPopup).
	if not GameStats.changed.is_connected(_on_stats_changed_for_xp):
		GameStats.changed.connect(_on_stats_changed_for_xp)
	# A rank-up's reward is HELD while a game is on, for the post-game wheel to
	# reveal (RankRewardQueue, RankRewardPage).
	RankRewardQueue.hold_while(holds_rank_rewards)
	# Register as the mounted overworld so overworld-active items (Ride the Bus,
	# Wand of Wishing) can route their effect here, and so item pickups refresh
	# the inventory panel.
	GameState.set_overworld_context(self)
	# An item's effects have to show the moment it's picked up: a pickup fires its
	# item_acquired effects (Lunch's +2 Max Health / +2 Health) outside any loop
	# resolve, so the HUD is repainted off the state signals rather than waiting for
	# the next loop_changed.
	if not GameState.inventory_changed.is_connected(_on_inventory_changed):
		GameState.inventory_changed.connect(_on_inventory_changed)
	if not GameState.hp_changed.is_connected(_on_vitals_changed):
		GameState.hp_changed.connect(_on_vitals_changed)
	if not GameState.stats_changed.is_connected(_on_stats_changed):
		GameState.stats_changed.connect(_on_stats_changed)
	# A relic or an event GRANTING loot asks rather than filling the pack (§4.3).
	# Connected here rather than at the grant sites so anything that pays out loot —
	# an item, an event, the dev panel — comes through the same question, and so that
	# GameState can tell whether there is a screen to ask on at all: with nobody
	# connected it grants directly, which is what keeps headless runs and the tests
	# working unchanged.
	if not GameState.loot_offered.is_connected(_on_loot_offered):
		GameState.loot_offered.connect(_on_loot_offered)
	# …and a CURSE CARD handed out (docs/loot-passives.md §18) is PLACED on a loot
	# modal of its own that cannot be skipped. Connected here for the same reason:
	# with nobody listening, GameState places it itself.
	if not GameState.curse_offered.is_connected(_on_curse_offered):
		GameState.curse_offered.connect(_on_curse_offered)
	# …and a RELIC a payout hands over (the Blood Donation Machine's bag) asks on
	# the item modal, the same Take / Leave a chest gets.
	if not GameState.items_offered.is_connected(_on_items_offered):
		GameState.items_offered.connect(_on_items_offered)
	# Machines appearing or leaving. Off the signal rather than at the spawn
	# sites, so anything that spawns one — an event, the dev panel, whatever comes
	# next — puts it on the page without knowing the panel exists.
	if not ObjectSystem.objects_changed.is_connected(_sync_object_panel):
		ObjectSystem.objects_changed.connect(_sync_object_panel)
	# Gold moves on its own signal, not on stats_changed: a defeat pays mid-resolve
	# and a purchase pays with no loop event at all, so the purse would otherwise
	# sit on a stale number until something else happened to repaint the header.
	if not GameState.gold_changed.is_connected(_on_gold_changed):
		GameState.gold_changed.connect(_on_gold_changed)
	if not ShopSystem.bar_changed.is_connected(_paint_shop_bar):
		ShopSystem.bar_changed.connect(_paint_shop_bar)
	# A status applied off a loop resolve (a location entered, an item picked up)
	# changes what the checklist says the player has to DO, so it repaints the
	# screen rather than just the HUD strip (§13). Note _refresh rebuilds the
	# STANDING list only — a status landing mid-report updates the strip and waits,
	# because rebuilding the report step would throw away the boxes already ticked.
	# Through the loop's own gate, not straight to `_refresh`: a status is set once
	# per change of Health (_sync_conditional_statuses), so a game's heals and hits
	# repainted the whole page once each — the play bot saw 5,000 nodes in a frame
	# from it (4 Dec 2026). The gate repaints at once on the first and owes the
	# rest to the frame's end (_on_loop_changed).
	if not GameState.player_statuses_changed.is_connected(_on_loop_changed):
		GameState.player_statuses_changed.connect(_on_loop_changed)
	# Arrivals salt the offering draw so a revisit isn't a rerun (§_offer_seed).
	if not GameState.current_game_changed.is_connected(_on_arrived):
		GameState.current_game_changed.connect(_on_arrived)
	# Every defeated enemy banks a chest (§8); redeem them into RewardScreens when
	# the board is idle — one screen per chest, so several defeats in one game pop
	# several rewards in a row.
	if not TriggerBus.chest_granted.is_connected(_on_chest_granted):
		TriggerBus.chest_granted.connect(_on_chest_granted)
	# A Mysterious Mask banks a choice of characters the same way (§3.1).
	if not GameState.mask_granted.is_connected(_on_mask_granted):
		GameState.mask_granted.connect(_on_mask_granted)
	# Every defeated enemy drops an item, and the drop ASKS to be taken (§8) rather
	# than banking a RewardScreen chest.
	if not GameLoop2.enemy_defeated.is_connected(_on_enemy_defeated):
		GameLoop2.enemy_defeated.connect(_on_enemy_defeated)
	# A location was dealt (docs/locations-design.md): the strip and its chip
	# repaint; a difficulty up's card toast is `_announce_difficulty_step`'s.
	if not GameLoop2.location_changed.is_connected(_on_location_changed):
		GameLoop2.location_changed.connect(_on_location_changed)
	_warm_screens.call_deferred()
	# A save being resumed takes precedence over booting a fresh run: the state is
	# already on GameState / GameLoop2, and this restores the screen over it.
	if SaveSystem.has_pending_resume():
		resume_run(SaveSystem.take_pending_view_state())
		return
	# The menu stashes the chosen 2.0 character here before entering the scene.
	var pending: StringName = GameState.get_meta("pending_character2", &"")
	if pending != &"":
		GameState.remove_meta("pending_character2")
	# …and the player picked before them (docs/players-design.md).
	var player: StringName = GameState.get_meta("pending_player2", Data.BASIC_PLAYER)
	if GameState.has_meta("pending_player2"):
		GameState.remove_meta("pending_player2")
	start_run(pending, player)

# THE ON-DEMAND SCREENS ARE COMPILED IN THE BACKGROUND once the page is up. They
# are reached by path so the page does not pay for them on the way in (see the
# note above ROUTE_ARROW), and that moved their compile to the first click:
# 1.7 s between them, a quarter of a second for the map and a third for the
# Collection, every session (owner, 5 Nov 2026: screens "take a beat to open").
# Loaded on worker threads instead, they are ready before anyone reaches for
# them; a `load()` of one still on its way simply waits for it. Once a process,
# and not in a headless run, where no one is waiting on a screen and a test suite
# builds this page hundreds of times.
const WARM_SCREENS := [RUN_MAP_MODAL_SCRIPT, COLLECTION_SCRIPT, SHOP_MODAL_SCRIPT,
	RUN_OVER_SCREEN_SCRIPT, GRAVEYARD_PANEL_SCRIPT,
	SETTINGS_MODAL_SCRIPT, TIER_LIST_SCREEN_SCRIPT, REWARD_SCREEN_SCRIPT,
	CAMP_SCREEN_SCRIPT, EVENT_MODAL2_SCRIPT, DEATH_CARD_SCRIPT, RUN_LOG_SCREEN_SCRIPT,
	OWNED_PICK_SCRIPT]
static var _screens_warmed: bool = false

func _warm_screens() -> void:
	if _screens_warmed or DisplayServer.get_name() == "headless":
		return
	_screens_warmed = true
	for path in WARM_SCREENS:
		if not ResourceLoader.has_cached(path):
			ResourceLoader.load_threaded_request(path, "", true)
			ExitCleanup.requested(path)   # collected if the game closes first

# --- public actions (buttons + tests call these) --------------------------

# Boot a fresh 2.0 run: roll the amulet and the three candidate starts, apply the
# 2.0 character loadout, and open on the CHOOSE-YOUR-START panel. The player has no
# position on the graph until choose_start() puts them on one, so the first real
# offering is drawn from whichever start they take. `character_id` empty -> the
# first authored 2.0 character.
func start_run(character_id: StringName = &"", player_id: StringName = Data.BASIC_PLAYER) -> void:
	# Whatever the last run left on the page goes with it: a verdict screen, a
	# resolve still being played back, an offering, a piece's use left open.
	_dismiss_run_over()
	_dismiss_uses()
	_dismiss_post_game()
	_after_report = false
	# …and the three screens that describe a run rather than sitting over it: an
	# offered game's card, the route map, and a start screen that never got
	# answered. All three outlive the run they were drawn from, and all three were
	# left standing by `New run` — the card describing a game off the old offering,
	# the map routed from a position that no longer exists, and a start screen
	# offering the OLD roll's roads (`_open_start_picker` will not replace one that
	# already exists, so without this the player answers the wrong question).
	_dismiss_choice_modal()
	_dismiss_route_map()
	_dismiss_offer_path()
	_close_start_picker()
	# …and the run's own record, which is about to be a record of a run that no
	# longer exists (GameLog is cleared with the run).
	_dismiss_history()
	_dismiss_splits()
	# …and the old run's toasts ("Switch your Twitch category to …" a game this
	# run is not on).
	if _toasts != null and is_instance_valid(_toasts):
		_toasts.clear()
	_resolving = false
	_attempt_resolve = false
	_board.clear_fx()
	_visits.clear()
	_last_played_game = null
	_chosen = {}
	_choices.clear()
	_drop_queue.clear()
	_slot_enemies.clear()
	_slot_enemy_key = ""
	# …and everything a run can be standing in the middle of: a node's shop, a
	# detour waiting to ask where to carry on from, a boss round already announced.
	_leave_node()
	_pending_shop = &""
	_pending_event = null
	_pending_event_node = &""
	_pending_deal = false
	_return_choice = &""
	_pending_detour = false
	_play_return_to = &""
	_play_payload = []
	_play_payload_text = ""
	_boss_notice_for = -1
	# THE RUN IS RESET BEFORE THE MAP IS ROLLED, and that order is now load-bearing
	# rather than incidental. `GameLoop2.start_run` calls `GameState.reset_run`,
	# which decides the run's seed (the custom-start screen's number, or a fresh
	# roll) and seeds every stream in the game off it. The amulet and the opening
	# three are drawn from `_rng` — so if they were drawn first, as they used to be,
	# they would come off whatever stream the last screen left behind and the seed
	# would describe a map it had not chosen.
	#
	# Nothing in `pick_amulet_and_starts` reads the run state this clears: it asks
	# RunConfig, Settings and the catalog, and `GameStats` for the LIFETIME record.
	# So it is safe on this side of the reset, and only correct on this side.
	# The roster's FIRST entry when nobody chose — which the menu always does
	# (`_begin_run` sets `pending_character2`), so this is the headless / test path.
	# It is the sheet's first row now rather than the filesystem's, because `Data`
	# sorts what it loads; before that this line's answer depended on the disk.
	var ch: CharacterData = Data.get_character2(character_id)
	if ch == null:
		var roster: Array = Data.all_characters2()
		ch = roster[0] if not roster.is_empty() else null
	GameLoop2.start_run(ch, player_id)
	_rng.seed = GameState.run_seed
	var pick: Dictionary = RunGraph.pick_amulet_and_starts(_rng)
	_start_floor = int(pick.get("floor", RunGraph.ROUTE_SLACK_FLOOR))
	# Belt and braces: whatever a run reset touches, this screen is still the
	# mounted overworld, and scrolls / overworld actives / saving all look it up.
	GameState.set_overworld_context(self)
	_dash_mode = false
	_dashed_here = false
	_scramble_salt = 0
	_banner.hide()
	_start_options = _build_start_options(pick)
	if _start_options.is_empty():
		# No graph to route (an empty / heavily filtered catalog): there is nothing
		# to choose between, so fall straight through to the ordinary offering
		# rather than parking the run on an empty panel.
		_phase = Phase.SELECT
		_build_choices()
		_refresh()
		return
	_phase = Phase.START_SELECT
	_refresh()
	_scroll_to_top()
	_open_start_picker()

# --- the opening screen ----------------------------------------------------
#
# The choice of road is `StartPicker`, a screen of its own raised over this page
# rather than drawn into it. The run is rolled HERE, in `start_run`, exactly as it
# always was — the reset that decides the seed has to happen before the map is
# drawn from it (see the note above `GameLoop2.start_run`), and moving that into a
# menu screen would mean either rolling the graph twice or booting the run from
# somewhere that has no business booting one. So the page still owns the run, and
# the screen is a view of `_start_options` that reports an index back.
#
# The page is hidden underneath it, and so is the pinned header: at this moment
# the bar is reporting a Health pool, a purse, a character and a road walked that
# no run has yet, and the page behind is a board with an empty grid on it. Both
# come back the moment a road is taken.
func _open_start_picker() -> void:
	if _start_picker != null and is_instance_valid(_start_picker):
		return
	if _start_options.is_empty():
		return
	_start_picker = StartPicker.open(self)
	_start_picker.chosen.connect(_on_start_chosen)
	_start_picker.cancelled.connect(_on_start_cancelled)
	_set_run_page_visible(false)

func _on_start_chosen(index: int) -> void:
	# choose_start closes the picker itself, so a road taken from a test and a road
	# taken from the screen leave the page in the same state.
	choose_start(index)

func _on_start_cancelled() -> void:
	_close_start_picker()
	menu_action(MenuItem.MAIN_MENU)

func _close_start_picker() -> void:
	if _start_picker != null and is_instance_valid(_start_picker):
		_start_picker.close()
	_start_picker = null
	_set_run_page_visible(true)

# The pinned header stands down while the start screen is up: at that moment the
# bar is reporting a Health pool, a purse, a character and a road walked that no
# run has yet. `_show_header` is the same switch the tier board used to use, so
# there is one way to put the bar down and one way to bring it back.
#
# THE PAGE ITSELF IS NOT HIDDEN, and that is deliberate rather than an oversight.
# Hiding the ScrollContainer was the obvious way to do this and it broke the board:
# a `BattlefieldView` inside a hidden scroll region fits itself to a viewport it
# can no longer measure and settles at a minimum height of ~1703px instead of
# ~570, and because a hidden container does not re-sort, that layout was still
# sitting there when the page came back — so the first `_refresh` after a start
# measured a page nearly three times its real height. (`test_overworld2`'s four
# `_assert_fits` guards all caught it, at 1703 of 625, which is what this note is
# doing here.) The start screen is opaque and covers the whole canvas anyway, so
# there is nothing to gain from hiding what is behind it.
func _set_run_page_visible(on: bool) -> void:
	_show_header(on)

# The choose-your-start cards from a RunGraph.pick_amulet_and_starts() result: the
# amulet is recorded on the run (hidden from the player — only the DISTANCE to it
# shows) and each option is resolved to its GameData. Options whose game is missing
# from the catalog are dropped rather than rendered as a blank card.
# Each option also carries the goal-enemy waiting at that game, because the start
# is now a game you PLAY rather than a doorstep you stand on (see choose_start) —
# and a card you are going to fight at has to say what is standing there before
# you press it, exactly as every other card in the run does.
func _build_start_options(pick: Dictionary) -> Array:
	var out: Array = []
	if pick.is_empty():
		return out
	GameState.amulet_game_id = StringName(pick.get("amulet_id", ""))
	for opt in pick.get("options", []):
		var g: GameData = Data.get_game(StringName(opt.get("start_id", "")))
		if g == null:
			continue
		out.append({
			"game": g,
			"type": int(opt.get("type", g.type)),
			"path_len": int(opt.get("path_len", 0)),
			"in_window": bool(opt.get("in_window", true)),
			# Rolled once, when the picker is built: a re-render must not reroll what
			# is waiting, or the card would say something different every repaint.
			# The run has not started, so this is always the Low tier and never a boss.
			"enemy": GameLoop2.roll_enemy(GameLoop2.game_type_key(g), _current_tier()),
		})
	# THE MAP'S KINDS, once the Amulet and the cards it is offered against are
	# both known (§19.3). This is the only place they are ever assigned: they are
	# frozen from here to the end of the run, and a load restores them off the
	# save rather than coming back through here.
	#
	# It rides `_rng`, which is seeded from `GameState.run_seed` a few lines up in
	# `_begin_run`, so the same seed deals the same map.
	var start_ids: Array = []
	for opt in out:
		start_ids.append((opt["game"] as GameData).id)
	# What the NEXT run's panel keeps off itself (RunGraph, NO REPEATS) — recorded
	# as the panel is shown, so walking away from it still counts as seeing it.
	GameStats.record_start_panel(start_ids)
	# THE RUN'S RIFTS (docs/rifts-design.md), laid before the kinds so the graph
	# the kinds are dealt over is the one the run will walk, and so every rift game
	# is stamped Enemies. Recorded once here for the rotation, which saves last
	# run's rift games for last.
	var dealt: Array = pick.get("rifts", [])
	GameState.set_rifts(dealt)
	if not dealt.is_empty():
		var rift_ids: Array = []
		for r in dealt:
			rift_ids.append(String(r["game"]))
		GameStats.record_rifts(rift_ids)
	return out

# One start option in the shape the offering's cards and GameChoiceModal read, so
# the whole of that machinery works on the picker without a second version of it.
# The start game is its own slot — nothing has been transmuted yet.
func _start_choice(index: int) -> Dictionary:
	if index < 0 or index >= _start_options.size():
		return {}
	var opt: Dictionary = _start_options[index]
	var game: GameData = opt["game"]
	return {
		"game": game, "enemy": opt.get("enemy"), "slot": game.id,
		"boss": false, "amulet": game.id == GameState.goal_game_id(),
		"repeat": GameState.has_played_game(game.id),
	}

# Clicking a start card opens the ordinary card popup over it — the enemy waiting
# there, its goal, the shields the game grants, the connections it opens onto, and
# the route from it. Bash and Transmute are withheld: they reshape an OFFERING,
# and the picker is three roads out of the same run rather than a table of cards
# that can be refilled.
func open_start_choice(index: int) -> GameChoiceModal:
	if _phase != Phase.START_SELECT or index < 0 or index >= _start_options.size():
		return null
	if _choice_modal != null and is_instance_valid(_choice_modal):
		return _choice_modal
	var opt: Dictionary = _start_options[index]
	var choice: Dictionary = _start_choice(index)
	var modal := GameChoiceModal.open(self, index, choice, {
		# Above the start screen, which is a full page on a layer of its own — the
		# popup's default 124 is underneath it. See StartPicker.MODAL_LAYER.
		"layer": StartPicker.MODAL_LAYER,
		"route": {
			"text": _start_distance_text(int(opt["path_len"])),
			"tip": "The shortest route from %s to %s, the game this run ends on." % [
				opt["game"].display_name, amulet_name()],
			"color": UITheme.GOLD,
		},
		# The pace, stated ABSOLUTELY rather than as the offering's "speeds up /
		# slows down". There is nowhere to compare against yet — the run has no
		# position — and the amulet distances that comparison reads are not built
		# until the first offering is.
		"pace": _start_pace_note(int(opt["path_len"])),
		"shields": GameLoop2.shields_for_game(choice["game"]),
		"bodies": _bodies_note(choice),
		"extra_bodies": maxi(_offering.bodies_expected(choice) - 1, 0) if _offering != null else 0,
		"no_verbs": true,
		"action_text": "▶  Start at %s" % opt["game"].display_name,
		"action_tip": "Begin the run here — you go and play this game for real, right now.",
	})
	_choice_modal = modal
	modal.chose.connect(choose_start)
	modal.finished.connect(func(): _choice_modal = null)
	return modal

# turn_note's answer for a start: how hard the board fills at that distance from
# the Amulet, said outright. Same ladder, same colours — only the sentence is
# different, because there is no "here" to be faster or slower than.
func _start_pace_note(hops: int) -> Dictionary:
	var pressure: int = RunDifficulty.pressure_for_hops(hops)
	return {
		# SILENT WHEN THE ANSWER IS ZERO. A pace row is a WARNING, and "no bodies
		# there" is a warning about nothing. The row is dropped instead (an empty
		# text draws nothing, see GameChoiceModal._fact_line's caller), so seeing
		# one at all means the end of a game there really does stand bodies up.
		"text": ("" if pressure <= 0
			else "☠ %s walk on at the end of each game there" % (
				RunDifficulty.bodies_text(pressure))),
		"color": RunDifficulty.band_color(pressure),
		"bodies": pressure,
		"tip": "Standing there, every game that ends stands up %s at the back.\n\n%s" % [
			RunDifficulty.bodies_text(pressure), RunDifficulty.ladder_text(pressure)],
	}

# Take the offered start at `index` (choose-your-start, Phase.START_SELECT).
#
# The start used to be a doorstep: you landed on the game, nothing spawned, no
# shields were granted, and the run's first real game was whatever you travelled
# to from it. It is a GAME now — its goal-enemy spawns and stands on the board
# with the rest, it hands over its shields, and the run opens on the report panel
# with something to beat. Mechanically this is the commit half of `pick`, which
# is why it reads the same: one path, so a start and a travel cannot drift.
func choose_start(index: int) -> void:
	if _phase != Phase.START_SELECT or index < 0 or index >= _start_options.size():
		return
	var opt: Dictionary = _start_options[index]
	var game: GameData = opt["game"]
	# The opening screen goes, and the run's own page comes back from under it —
	# along with anything that screen raised over itself, since a road's card and
	# its optimal path are both about a choice that has just been made. Done here
	# rather than in the screen's own handler so that a road taken by a test —
	# which calls this directly — leaves the page in the same state as one taken by
	# a player.
	_dismiss_choice_modal()
	_dismiss_route_map()
	_dismiss_offer_path()
	_close_start_picker()
	GameState.start_game_id = game.id
	GameState.set_current_game(game.id)
	GameLog.add("Starting the run at %s (%s) — %s from the Amulet." % [
		game.display_name, RunGraph.type_label(int(opt["type"])),
		Plural.count(int(opt["path_len"]), "game")],
		UITheme.GOLD)
	_chosen = _start_choice(index)
	_dashed_here = false
	_start_options.clear()
	# The offering behind the report panel is the start game's neighbours: the
	# checklist reads `_chosen`, but a Scramble or a Dash taken while playing needs
	# a table to act on, and so does the return from the report.
	_build_choices()
	if _chosen.get("enemy") != null:
		_begin_game(game, _chosen["enemy"], _current_tier())
		_phase = Phase.PLAYING
		_populate_play_panel()
	else:
		# No goal-enemy could be rolled at all (an empty roster). There is nothing to
		# play for, so the start falls back to what it always was — a place to stand.
		_phase = Phase.SELECT
	_refresh()
	_scroll_to_top()
	# The run is now a real run — park a recovery point on it straight away.
	autosave()

# Resume a loaded save: the run state is already on GameState / GameLoop2 (see
# SaveSystem), so this only rebuilds the SCREEN over it. `view` is whatever
# capture_view_state() stored; an empty one (a save written outside the overworld,
# or a pre-2.0 save) falls back to a fresh offering at the saved position.
func resume_run(view: Dictionary) -> void:
	if view.is_empty():
		_phase = Phase.OVER if GameLoop2.run_over else Phase.SELECT
		_start_options.clear()
		_build_choices()
		_refresh()
		return
	restore_view_state(view)

# --- saving the run -------------------------------------------------------
#
# GameState + GameLoop2 hold the RUN (health, verbs, inventory, the enemy stack,
# the destroyed games); this screen holds the bit of it you can see — which cards
# are on the table, which game is in play, which drops are still unanswered. Neither
# half restores a usable run on its own, so the save carries both: SaveSystem
# writes the run and asks the mounted overworld for the view (capture_view_state),
# and a load hands the view back here (restore_view_state).

# One queued payout's entries, whichever shape it was queued in: a bare Dictionary
# (a game's own single piece) or an Array of them (a relic's grant). Deep-copied,
# because both sides of a save are handing the run its own state back.
func _loot_payload(raw) -> Variant:
	if raw is Array:
		var out: Array = []
		for entry in raw:
			if entry is Dictionary:
				out.append((entry as Dictionary).duplicate(true))
		return out
	return (raw as Dictionary).duplicate(true) if raw is Dictionary else {}

func capture_view_state() -> Dictionary:
	var starts: Array = []
	for opt in _start_options:
		var sg: GameData = opt["game"]
		var se: GoalEnemyData = opt.get("enemy")
		starts.append({
			"game": String(sg.id), "type": int(opt["type"]),
			"path_len": int(opt["path_len"]), "in_window": bool(opt.get("in_window", true)),
			# The card says what is waiting at that start, and a save taken on the
			# picker has to come back saying the same thing.
			"enemy": String(se.id) if se != null else "",
		})
	var choices: Array = []
	for c in _choices:
		choices.append(_serialize_choice(c))
	var visits: Dictionary = {}
	for gid in _visits.keys():
		visits[String(gid)] = int(_visits[gid])
	# One entry per waiting CHEST, each an array of the ids it is offering — so a
	# boss's Medium chest comes back as the same two-item question after a reload
	# rather than collapsing into one. Older saves wrote a bare id per chest and
	# are read back as a chest of one (see the restore side).
	# A LOOT payout in the queue is saved as the entry itself rather than as a list
	# of ids — it is not an ItemData and has no catalogue row to be looked back up
	# by, since the horse roll on it already happened (§4.3).
	var drops: Array = []
	for d in _drop_queue:
		if d.has("loot"):
			# EITHER SHAPE. A game's own payout queues ONE entry (`_queue_loot_drop`)
			# and a relic's grant queues the whole handful (`_on_loot_offered`, which
			# is what Mom's Coin Purse pays) — LootDropModal has always taken both,
			# and this cast only ever saw the first. It threw on the second, taking
			# the autosave down with it, and the queue is only ever non-empty at a
			# save now that the post-combat screen hands its own drops back.
			drops.append({"loot": _loot_payload(d["loot"])})
			continue
		var ids: Array = []
		for it in _drop_items(d):
			ids.append(String((it as ItemData).id))
		# A ROLLED chest keeps how it was rolled, so it can still be re-rolled after
		# a reload. Written as a dictionary only then: a chest of named items is
		# the bare list it always was.
		# The same for one already opened, so a reload does not open it again.
		var kept := {"ids": ids}
		if d.get("roll") is Dictionary:
			kept["roll"] = (d["roll"] as Dictionary).duplicate()
		if bool(d.get("opened", false)):
			kept["opened"] = true
		drops.append(kept if kept.size() > 1 else ids)
	return {
		"phase": _phase,
		"start_options": starts,
		"choices": choices,
		"chosen": _serialize_choice(_chosen),
		"dash_mode": _dash_mode,
		"dashed_here": _dashed_here,
		"scramble_salt": _scramble_salt,
		"return_choice": String(_return_choice),
		# A DETOUR IN FLIGHT (§10): the game to head back to, the payout, and whether
		# its far side is owed. Not saved until 4 Dec 2026, and a detour is a whole
		# game played for real — a player who closed the game in the middle of one
		# came back with no way home and no payout, stranded for good when the
		# detour's game is off the map (the play bot found it: an offering with
		# nothing in it). `restore_view_state` picks the far side back up.
		"detour_back": String(_play_return_to),
		"detour_payload": _play_payload.duplicate(true),
		"detour_payload_text": _play_payload_text,
		"detour_pending": _pending_detour,
		"detour_beaten": _detour_beaten,
		# The shop is a place on the page now, so a run saved standing in one comes
		# back standing in it (the shelf itself lives on GameState either way).
		"shop_open": String(_shop_here),
		"visits": visits,
		"drops": drops,
		"last_played_game": String(_last_played_game.id) if _last_played_game != null else "",
		# THE RUN'S RANDOM STREAM, WHERE IT HAD GOT TO. `drop_rng()` has always
		# described itself as the stream "the whole run rolls from ... because a save
		# restores it" — and until this pair of keys existed, it did not: `_ready`
		# called `randomize()` on every mount, so a reload dealt a brand new stream.
		# The OFFERING survived that (it is hashed off `_offer_seed`, and the slot
		# enemies are serialized above), which is exactly why the hole was easy to
		# miss — but every roll still to come did not. A drop you didn't like, a
		# level-up's stats, a card teleport's destination and an escape's could all
		# be re-rolled by loading the save again. That is save-scumming, in the genre
		# least able to afford it.
		#
		# BOTH keys are needed and they mean different things: `seed` is where the
		# stream started, `state` is how far along it the run has walked. Restoring
		# only the seed would rewind the run to its first roll.
		#
		# STORED AS STRINGS, WHICH IS NOT FUSSINESS. A save is JSON, and Godot's JSON
		# parser hands a number back as a FLOAT once it is large enough — which these
		# always are, being 64-bit. Round-tripped as numbers they come back close and
		# wrong: measured, a state of 5531002124596741464 returned as
		# 5531002124596742144, off by 680 in the low bits. That is the worst possible
		# failure for this, because a PCG's next output rides on the HIGH bits — so
		# the first roll after a load still matches and the stream silently diverges a
		# few rolls later, which reads as "reloading sometimes changes things" rather
		# than as a bug with a cause. A decimal string round-trips exactly.
		"rng_seed": str(_rng.seed),
		"rng_state": str(_rng.state),
	}

func restore_view_state(view: Dictionary) -> void:
	# THE STREAM FIRST, because restoring the rest of the view can roll from it —
	# a start option whose enemy has left the catalog re-rolls one a few lines
	# down, and that roll should come out of the run's own stream rather than out
	# of the randomized one `_ready` left behind.
	#
	# A save written before these keys existed has neither, and gets the stream it
	# already had: `randomize()` ran at mount, and there is nothing better to say
	# about a run whose rolls were never recorded. `seed` is assigned before
	# `state` on purpose — setting `seed` RESETS `state`, so the other order would
	# throw away the position we just restored.
	# `_rng_int` because these are written as decimal STRINGS (see the note in
	# capture_view_state) — and read tolerantly, so a capture taken in memory and
	# never sent through JSON, which is what the tests do, restores the same way.
	if view.has("rng_seed"):
		_rng.seed = _rng_int(view["rng_seed"])
	if view.has("rng_state"):
		_rng.state = _rng_int(view["rng_state"])
	_start_options.clear()
	for s in view.get("start_options", []):
		var sg: GameData = Data.get_game(StringName(s.get("game", "")))
		if sg != null:
			# A save written before starts carried an enemy (or one whose enemy has
			# left the catalog) rolls a fresh one rather than coming back to a card
			# with nothing standing on it.
			var se: GoalEnemyData = Data.get_goal_enemy_any(StringName(s.get("enemy", "")))
			if se == null:
				se = GameLoop2.roll_enemy(GameLoop2.game_type_key(sg), _current_tier())
			_start_options.append({
				"game": sg, "type": int(s.get("type", sg.type)),
				"path_len": int(s.get("path_len", 0)),
				"in_window": bool(s.get("in_window", true)),
				"enemy": se,
			})
	_choices.clear()
	_key_cards.clear()
	for c in view.get("choices", []):
		var restored: Dictionary = _deserialize_choice(c)
		if not restored.is_empty():
			_choices.append(restored)
			# The rift cards' destinations, which the amulet distances read.
			if restored.has("rift_key"):
				_key_cards[StringName(restored["slot"])] = StringName(restored["rift_key"])
	_chosen = _deserialize_choice(view.get("chosen", {}))
	_dash_mode = bool(view.get("dash_mode", false))
	_dashed_here = bool(view.get("dashed_here", false))
	_scramble_salt = int(view.get("scramble_salt", 0))
	# A run saved on the stay-or-return screen comes back to it: `_choices` already
	# holds the two destination cards, and this is what makes them mean "move here"
	# rather than "travel and play".
	_return_choice = StringName(view.get("return_choice", ""))
	# …and a detour comes back in flight. One already played to its verdict owes
	# its far side (the payout, then stay-or-return, or the walk home from an
	# off-map game): nothing else will ask for it after a reload, so it is asked
	# here, once the page is up.
	_play_return_to = StringName(view.get("detour_back", ""))
	var detour_payload = view.get("detour_payload", [])
	_play_payload = (detour_payload as Array).duplicate(true) if detour_payload is Array else []
	_play_payload_text = String(view.get("detour_payload_text", ""))
	_pending_detour = bool(view.get("detour_pending", false))
	_detour_beaten = bool(view.get("detour_beaten", false))
	if _pending_detour:
		_finish_pending_detour.call_deferred()
	_visits.clear()
	var shop_open: StringName = StringName(view.get("shop_open", ""))
	if shop_open != &"":
		_set_shop_here(shop_open)
		# A reload is not an arrival: the run walked in before it was saved.
		_shop_entered_here = ShopSystem.has_seen(shop_open)
	var vs: Dictionary = view.get("visits", {})
	for gid in vs.keys():
		_visits[StringName(gid)] = int(vs[gid])
	_drop_queue.clear()
	for raw in view.get("drops", []):
		if raw is Dictionary and (raw as Dictionary).has("loot"):
			_drop_queue.append({"loot": _loot_payload(raw["loot"])})
			continue
		# An older save wrote one id per chest; a current one writes the list the
		# chest is offering. Both land as a list here.
		var how = (raw as Dictionary).get("roll") if raw is Dictionary else null
		var opened: bool = raw is Dictionary and bool(raw.get("opened", false))
		if raw is Dictionary:
			raw = (raw as Dictionary).get("ids", [])
		var ids: Array = raw if raw is Array else [raw]
		var offer: Array = []
		for iid in ids:
			var it: ItemData = Data.get_item2(StringName(iid))
			if it != null:
				offer.append(it)
		if not offer.is_empty():
			var entry: Dictionary = {"items": offer}
			if opened:
				entry["opened"] = true
			if how is Dictionary:
				entry["roll"] = {"boss": bool(how.get("boss", false)), "pool": String(how.get("pool", ""))}
			_drop_queue.append(entry)
	_last_played_game = Data.get_game(StringName(view.get("last_played_game", "")))
	# The enemies behind the restored cards are the saved ones, so seed the slot
	# cache with them — otherwise the next repaint would roll new ones.
	_slot_enemies.clear()
	_slot_enemy_key = "%s|%d" % [_offer_seed(), _current_tier()]
	for c in _choices:
		var cg: GameData = c["game"]
		_slot_enemies["%s>%s" % [String(c["slot"]), String(cg.id)]] = c["enemy"]
	_phase = int(view.get("phase", Phase.SELECT))
	# A game recorded as in play whose card no longer resolves (content removed from
	# the catalog since the save) would leave the report step with nothing to report
	# on; drop back to choosing rather than to a broken panel.
	if _phase == Phase.PLAYING and _chosen.is_empty():
		_phase = Phase.SELECT
		_build_choices()
	if GameLoop2.run_over:
		_phase = Phase.OVER
	_banner.hide()
	if _phase == Phase.PLAYING:
		_populate_play_panel()
	_refresh()
	if _phase == Phase.OVER:
		if GameLoop2.won:
			_show_banner("🏆  You cleared the Amulet — you win!", Color(0.95, 0.8, 0.2))
		else:
			_show_banner("💀  Run lost — Health reached 0.", Color(0.9, 0.3, 0.25))
	_scroll_to_top()
	# A save taken with a drop still unanswered asks about it again on the way back
	# in — the question is the only place the item exists.
	_pump_drops()

# One offered card as plain data. The enemy's pool is recorded alongside its id
# because a goal-enemy and a boss can't be told apart by id alone on the way back.
#
# THE KEYS ONLY SOME CARDS CARRY go too, written only when the card has them, and
# they are what the card MEANS rather than how it looks. A rift card (a Rift Key's,
# or the Void's free one) is `rift_key` + `free_rift`: without them a reloaded rift
# card was an ordinary card for a game OFF the map — picking it travelled there
# without laying the rift, and the run stood on a game with no roads out, with an
# empty offering for good. The test bot found it (4 Dec 2026: the Void, a camp,
# Continue, Slayblade). A stay-or-return card is `stay`: without it both cards
# came back meaning "head back".
func _serialize_choice(choice: Dictionary) -> Dictionary:
	if choice.is_empty():
		return {}
	var game: GameData = choice.get("game")
	var enemy: GoalEnemyData = choice.get("enemy")
	var out := {
		"slot": String(choice.get("slot", "")),
		"game": String(game.id) if game != null else "",
		"enemy": String(enemy.id) if enemy != null else "",
		"enemy_boss": enemy != null and enemy.is_boss(),
		"boss": bool(choice.get("boss", false)),
		"amulet": bool(choice.get("amulet", false)),
		"repeat": bool(choice.get("repeat", false)),
	}
	if choice.has("rift_key"):
		out["rift_key"] = String(choice["rift_key"])
	if choice.has("free_rift"):
		out["free_rift"] = bool(choice["free_rift"])
	if choice.has("stay"):
		out["stay"] = bool(choice["stay"])
	return out

func _deserialize_choice(raw) -> Dictionary:
	if not (raw is Dictionary) or (raw as Dictionary).is_empty():
		return {}
	var d: Dictionary = raw
	var game: GameData = Data.get_game(StringName(d.get("game", "")))
	if game == null:
		return {}
	var slot: String = String(d.get("slot", ""))
	var out := {
		"game": game,
		"enemy": Data.get_goal_enemy_any(StringName(d.get("enemy", ""))),
		"slot": StringName(slot if slot != "" else String(game.id)),
		"boss": bool(d.get("boss", false)),
		"amulet": bool(d.get("amulet", false)),
		"repeat": bool(d.get("repeat", false)),
	}
	if d.has("rift_key"):
		out["rift_key"] = StringName(d["rift_key"])
	if d.has("free_rift"):
		out["free_rift"] = bool(d["free_rift"])
	if d.has("stay"):
		out["stay"] = bool(d["stay"])
	return out

# The name a save defaults to: whatever this run was last saved as, else the
# character and where they are, which is what the Continue list shows anyway.
func default_save_name() -> String:
	if GameState.save_name.strip_edges() != "":
		return GameState.save_name
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	var who: String = ch.display_name if ch != null else "Run"
	var g: GameData = Data.get_game(GameState.current_game_id)
	return "%s — %s" % [who, g.display_name] if g != null else who

# Write the run to a named save. Returns false on a blank name or a failed write.
func save_run(save_name: String) -> bool:
	var nm: String = save_name.strip_edges()
	if nm == "":
		return false
	if not SaveSystem.save_named(nm):
		Notifications.notify("Couldn't write the save.", UITheme.DANGER)
		return false
	GameLog.add("Saved run as \"%s\"." % nm, UITheme.SUCCESS)
	Notifications.notify("Saved \"%s\"." % nm, UITheme.SUCCESS)
	return true

# The recovery point the run keeps on its own: rewritten every time the run
# actually moves — a start taken, a game picked, a game reported — so quitting or
# crashing costs at most the attempts logged since. A finished run clears it
# instead: Continue must never offer a run that's already over.
func autosave() -> void:
	if GameLoop2.run_over:
		SaveSystem.clear_autosave()
		return
	SaveSystem.autosave()

# The Save button: name the run, then write it. Re-saving under the same name
# overwrites, which is what "save my run" means the second time.
#
# `after_save` runs only if the write actually landed, which is what lets "Save &
# exit" be one press without ever quitting on top of a failed save — a blank name
# or an unwritable file leaves the player exactly where they were.
func prompt_save(after_save: Callable = Callable()) -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Save run"
	dlg.ok_button_text = "Save"
	dlg.add_cancel_button("Cancel")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	var lbl := Label.new()
	lbl.text = "Name this save (an existing name is overwritten):"
	box.add_child(lbl)
	var edit := LineEdit.new()
	edit.text = default_save_name()
	edit.custom_minimum_size = Vector2(360, 0)
	box.add_child(edit)
	dlg.add_child(box)
	dlg.register_text_enter(edit)
	dlg.confirmed.connect(func():
		var written: bool = save_run(edit.text)
		dlg.queue_free()
		if written and after_save.is_valid():
			after_save.call())
	dlg.canceled.connect(func(): dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered(Vector2i(440, 190))
	edit.grab_focus()
	edit.select_all()

# Open the offered game at `index` for inspection (§4). Clicking a card no longer
# commits to it: it raises GameChoiceModal, which shows the optimal path from that
# game drawn as the real route ladder, what is waiting there, what it costs, and
# the button that answers the card — travel.
#
# UNLESS A VERB IS ARMED, in which case this click is the AIM and not the read: a
# card clicked with Bash up is bashed, and no popup opens. That is the whole of
# what arming buys — the offering stops being a row of things to inspect and
# becomes a row of targets — and it is why the verbs could move off the popup's
# action row: the gesture that spends them is now the same one that picks them
# out, rather than a button buried two clicks deep on a screen about travelling.
#
# The modal decides nothing itself. Every answer comes straight back out to the
# public verb it was always spelled as (pick / bash_choice / transmute_choice), so
# the modal is a way of ASKING and nothing more, and a headless test can still
# drive the run by calling those verbs directly.
#
# Returns the modal (or null when there's nothing to open — an armed click is one
# of those), so a test can answer it without a click.
func open_choice(index: int) -> GameChoiceModal:
	if _phase != Phase.SELECT or index < 0 or index >= _choices.size():
		return null
	if _choice_modal != null and is_instance_valid(_choice_modal):
		return _choice_modal
	# THE AIM. Taken before anything else this function does, because an armed click
	# is not an inspection at all — `bash_choice` and `transmute_choice` do their own
	# refusing (the Amulet, a slot with nothing left to connect to) and say so on
	# screen, so a refused aim leaves the verb up to be pointed somewhere else.
	if _armed_verb != &"" and not _asking_return():
		var verb: StringName = _armed_verb
		# Refused, and it said why on screen? Nothing was spent, so the verb stays up:
		# the player aimed at the wrong card, not at the wrong verb.
		if bash_choice(index) if verb == &"bash" else transmute_choice(index):
			_armed_verb = &""
		# One more pass either way. Both verbs rebuild the offering and refresh on
		# their own, and they did it while this was still marked armed, so the chips
		# and the prompt need a repaint to come back down.
		_refresh()
		return null
	var choice: Dictionary = _choices[index]
	var notes: Dictionary = {
		"route": route_note(choice),
		"pace": turn_note(choice),
		"shields": GameLoop2.shields_for_game(choice["game"]),
		"enemy_hidden": _enemy_hidden(choice),
		"hidden_note": "The Runic Dome hides what's here. You'll see the enemy, its goal and damage on arrival.",
		"bodies": _bodies_note(choice),
		"extra_bodies": maxi(_offering.bodies_expected(choice) - 1, 0) if _offering != null else 0,
	}
	# The stay-or-return question opens the same card for a different verb: it
	# MOVES the run rather than committing it to a game, so the card drops the two
	# things that would be lies on it (the enemy it would spawn, and the Bash /
	# Transmute that reshape an offering) and says what pressing it actually does.
	if _asking_return():
		var game: GameData = choice["game"]
		var staying: bool = bool(choice.get("stay", false))
		notes["move_only"] = true
		notes["action_text"] = ("▶  Stay at %s" if staying else "◀  Head back to %s") % game.display_name
		notes["action_tip"] = ("Carry on from here — the next offering is drawn from %s's neighbours."
			if staying else "Return to %s and carry on from there.") % game.display_name
		notes["move_note"] = ("You're already here. Nothing spawns; the next offering comes from this game's neighbours."
			if staying else "Nothing spawns. Go back to where the detour started and choose again.")
	var modal := GameChoiceModal.open(self, index, choice, notes)
	_choice_modal = modal
	modal.chose.connect(pick)
	modal.bashed.connect(bash_choice)
	modal.transmuted.connect(transmute_choice)
	modal.finished.connect(func(): _choice_modal = null)
	return modal

# Travel to the offered game at `index`: its goal-enemy spawns and we move there.
func pick(index: int) -> void:
	if _phase != Phase.SELECT or index < 0 or index >= _choices.size():
		return
	# The offering is showing the two ends of a detour rather than games to play,
	# so the same click means "stand here" instead of "go and play this" (§10).
	if _asking_return():
		_take_return_choice(index)
		return
	_chosen = _choices[index]
	if _arrive_home_if_due(StringName(_chosen.get("slot", &""))):
		return
	# Travelling moves the run, and the map is a picture of where it stood. Both
	# the card that opened this and any route map go with the offering they were
	# describing.
	_dismiss_choice_modal()
	_dismiss_route_map()
	_dismiss_offer_path()
	# A Dash pick spends a charge (§4) — it's the "select any connected game" verb.
	_dashed_here = _dash_mode
	if _dash_mode:
		GameState.dash_charges = maxi(0, GameState.dash_charges - 1)
		_dash_mode = false
	# A RIFT KEY CARD spends its key and opens its rift before the commit, so the
	# commit stands on a laid rift game (docs/rifts-design.md §8).
	if _chosen.has("rift_key"):
		_open_rift_key(_chosen)
	GameLog.arriving_at = _chosen["slot"]
	_begin_game(_chosen["game"], _chosen["enemy"], _current_tier())
	GameLog.arriving_at = &""
	# Move to the graph SLOT (a transmuted card plays an off-graph game but keeps
	# its position on the route toward the amulet).
	GameState.set_current_game(_chosen["slot"],
		_choices.map(func(c): return StringName(c.get("slot", &""))).filter(func(x): return x != &""))
	if _offering != null:
		_offering.reset_hover_grant()
	# You have left the node, so its shop comes off the page — the shelf itself
	# survives on ShopSystem, which is what makes coming back to it a real option.
	# The machines go too, and they do not survive: a Blood Donation Machine is
	# not a place you can come back to.
	_leave_node()
	_arrive_at_shop()
	# An armed verb doesn't survive committing to a game: the board it was aimed at
	# is about to be marched a column, and nothing has been spent either way.
	if _board != null:
		_board.disarm()
	_phase = Phase.PLAYING
	_populate_play_panel()
	_refresh()
	# The board is the hero of the playing screen, so land on it: the page stays at
	# the top and the checklist under the grid is a scroll away.
	_scroll_to_top()
	# Committing to a game is a move worth recovering to — the shields it granted
	# and the lost runs you're about to log all hang off it.
	autosave()

# COMMITTING TO A GAME, in one place. Every path that puts a game into play runs
# this and nothing else runs it: `pick` from the offering, `choose_start` at the
# run's opening, `arrive_at_game` off a teleport, and `_start_play_game` for an
# event's detour (§10).
#
# It was four copies of the same five lines, and they had already drifted: one of
# them grants the shields without saying so in the log. Four copies is also four
# places to edit every time what "committing" means changes, which it is about to
# (§19 — the escort goes, the spawn count arrives, and the difficulty counter
# ticks here).
#
# WHAT IT DELIBERATELY DOES NOT DO is the part the four callers genuinely disagree
# about: where `GameState.set_current_game` sits relative to this, whether
# `_leave_node` has anything to leave, and whether an armed verb is cancelled.
# Two of those differences look like bugs and one is load-bearing —
# `set_current_game` straddles `choose_game`, which runs `_pay_revivals` and fires
# `TriggerBus.game_selected` in between — so moving them is a change to make on
# purpose, with the suite watching, rather than smuggled into an extraction.
#
# `tier` is the run's tier and `game`'s own type is read off it here, so the
# node's second body (§19.4) is rolled from the bucket this card's enemy came out
# of. A transmuted card plays the replacement game, so it is that game's type
# both bodies answer to.
#
# `log_shields` is false for the detour alone, which is the drift noted above:
# it grants the armour silently. Kept as it was rather than quietly fixed.
# --- XP as it lands (XpPopup) ---------------------------------------------
#
# A goal ticked mid-game writes the record at once (ReportChecklist ->
# _record_defeat), and the game's and character's XP are read off that record, so
# the climb happens with the game still on. GameStats.changed is the cue; the
# check runs once a frame however many times it fired (a report fires it five
# times), and only while a game is in play — the report's own summary page shows
# the climb a report makes. `_xp_shown` is where the bars stood when they were
# last shown: the game's XP at pick time to start with (GameLoop2.rank_start).
const XP_POPUP_SCRIPT := "res://scripts/redesign2/XpPopup.gd"
var _xp_check_due: bool = false
var _xp_shown: Dictionary = {}
var _xp_popup: Control = null
var _xp_layer: CanvasLayer = null

func _on_stats_changed_for_xp() -> void:
	if _xp_check_due:
		return
	_xp_check_due = true
	_check_xp_gain.call_deferred()

func _check_xp_gain() -> void:
	_xp_check_due = false
	if not is_inside_tree() or _phase != Phase.PLAYING or _resolving or GameLoop2.run_over:
		return
	var gid: String = String(GameState.current_game_id)
	var cid: String = String(GameState.character_id)
	if gid == "":
		return
	var start: Dictionary = GameLoop2.rank_start
	if String(_xp_shown.get("game", "")) != gid or String(_xp_shown.get("character", "")) != cid:
		_xp_shown = {"game": gid, "character": cid,
			"xp": int(start.get("xp", GameRanks.xp(gid))) if String(start.get("game", "")) == gid \
				else GameRanks.xp(gid),
			"cxp": int(start.get("character_xp", GameRanks.character_xp(cid))) \
				if String(start.get("character", "")) == cid else GameRanks.character_xp(cid)}
	var gxp: int = GameRanks.xp(gid)
	var cxp: int = GameRanks.character_xp(cid)
	if gxp <= int(_xp_shown["xp"]) and cxp <= int(_xp_shown["cxp"]):
		return
	show_xp_gain(int(_xp_shown["xp"]), gxp, int(_xp_shown["cxp"]), cxp)
	_xp_shown["xp"] = gxp
	_xp_shown["cxp"] = cxp

# Slide the bars up from `gfrom`/`cfrom` to `gto`/`cto`. A card already up is
# replaced by one filling from where IT started, so a burst is one climb.
# Public for the tests. Returns the card.
func show_xp_gain(gfrom: int, gto: int, cfrom: int, cto: int) -> Control:
	if _xp_popup != null and is_instance_valid(_xp_popup) and not _xp_popup.is_queued_for_deletion():
		gfrom = mini(gfrom, int(_xp_popup.game_from))
		cfrom = mini(cfrom, int(_xp_popup.char_from))
		_xp_popup.queue_free()
	if _xp_layer == null or not is_instance_valid(_xp_layer):
		_xp_layer = CanvasLayer.new()
		_xp_layer.name = "XpLayer"
		# Over the page, under every modal (an event, a drop, the haul): a card
		# that only reports must not sit across one that asks something.
		_xp_layer.layer = UITheme.Layer.XP_CARD
		add_child(_xp_layer)
	_xp_popup = load(XP_POPUP_SCRIPT).open(self, _xp_layer,
		Data.get_game(GameState.current_game_id), gfrom, gto,
		Data.get_character2(GameState.character_id), cfrom, cto)
	# The card and the toast stack share the foot of the right column: the stack
	# rises over the card while it is up (XpPopup.foot_changed).
	_xp_popup.foot_changed.connect(_on_xp_foot)
	return _xp_popup

func _on_xp_foot(px: float) -> void:
	if _toasts != null and is_instance_valid(_toasts):
		_toasts.set_bottom_inset(px)

# WHILE A RANK-UP'S REWARD IS HELD FOR THE WHEEL (RankRewardQueue): a game in
# play, the report resolving, the haul not opened yet, and the haul's summary page
# while it still has the wheel to offer. Public for the tests.
func holds_rank_rewards() -> bool:
	if not is_inside_tree() or GameLoop2.run_over:
		return false
	if _phase == Phase.PLAYING or _resolving or not _post_snapshot.is_empty():
		return true
	return _post_screen != null and is_instance_valid(_post_screen) \
		and _post_screen.summary() != null

# The XP `game` had when it was picked (GameLoop2.rank_start), or its XP now when
# that was not recorded for it.
func _rank_from(game: GameData) -> int:
	if game == null:
		return 0
	var start: Dictionary = GameLoop2.rank_start
	if String(start.get("game", "")) == String(game.id):
		return int(start.get("xp", 0))
	return GameRanks.xp(game.id)

func _character_display_name() -> String:
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	return ch.display_name if ch != null else String(GameState.character_id).capitalize()

# The same for the character being played (§20.9).
func _character_rank_from() -> int:
	var start: Dictionary = GameLoop2.rank_start
	if String(start.get("character", "")) == String(GameState.character_id) \
			and start.has("character_xp"):
		return int(start["character_xp"])
	return GameRanks.character_xp(GameState.character_id)

func _begin_game(game: GameData, enemy: GoalEnemyData, tier: int,
		log_shields: bool = true) -> void:
	# A NEW GAME, A BARE FLOOR (§8.2). The haul screen has usually taken the floor
	# already (`_open_post_game`); this catches what it did not — a game left with
	# no haul screen, a piece put down between games — before this game's bodies
	# walk on.
	_drops.clear_floor()
	# Where the game's rank bar stood as it was picked (§20.4), for the end-of-game
	# screen to fill from.
	# …and its PARTS, so the report's summary can say what the gain was for.
	GameLoop2.rank_start = {"game": String(game.id), "xp": GameRanks.xp(game.id),
		"parts": GameRanks.xp_parts(game.id),
		"character": String(GameState.character_id),
		"character_xp": GameRanks.character_xp(GameState.character_id),
		"character_parts": GameRanks.character_xp_parts(GameState.character_id)} \
		if game != null else {}
	# THE TIER CAN STEP RIGHT HERE NOW (§19.6). The counter it reads is spawn
	# events, and an arrival that lands bodies IS one — so committing a game can
	# cross a band with nothing reported yet, which `games_played` never could.
	# GameLoop2.note_spawn_event has already grown the board by the time this
	# returns; the announcement follows the growth rather than waiting for a report
	# that would describe it a game late.
	# The run's FIRST game hands over its genre's kit (GameState.START_GEAR) —
	# from the panel or, on a custom run with none, from whatever card opened it.
	_grant_start_gear_once(game)
	_offer_start_choices()
	# NIGHTMARE's copies, owed since the card was played: "next turn" is the next
	# game, so they arrive as it starts, the way starting gear does.
	_grant_nightmare_copies()
	# Selecting the game hands over your ARMOUR for it (§3): 3 shields, 5 for a
	# Traditional roguelike, plus whatever "when a game is selected" items add.
	# BEFORE THE BOARD IS SET UP, not after (owner, 6 Nov 2026: bodies "pushed into
	# the player" were "ignoring the shields"): a body that walks on with no room
	# shoves its lane into you (§7.3a), and that crash used to land before this
	# game's shields existed, so it went straight to Health.
	var granted: int = GameLoop2.grant_selection_shields(game)
	if log_shields:
		GameLog.add("%s — %s, one hit stopped each." % [
			game.display_name, GameState.temp_shields_text(granted)], SHIELD_BLUE)
	var tier_before: int = _current_tier()
	var board_before := Vector2i(GameLoop2.grid_cols(), GameLoop2.grid_rows())
	_commit_board(game, enemy, tier)
	# THE GAME'S BOARD IS SET: its bodies have walked on (the `game_started` item
	# trigger, Ice Cube, the owner, 1 Dec 2026). After the board rather than with
	# `game_selected`, which fires BEFORE it for the shields' sake — an item that
	# acts on the enemies wants the ones this game brought.
	if not GameLoop2.run_over:
		GameState.fire_run_item_triggers("game_started", {"game_id": game.id})
	if not GameLoop2.run_over:
		_announce_difficulty_step(tier_before, board_before)
	_log_second_body()
	_remind_twitch_category(game)

# STARTING GEAR (GameState.START_GEAR), once per run. The loot goes straight into
# the pack; whatever does not fit is asked about on the drop screen rather than
# lost. A Strategy start's item chest joins the drop queue and opens at once,
# before anything has been played.
func _grant_start_gear_once(game: GameData) -> void:
	if game == null or GameState.start_gear_given or not GameState.start_gear_enabled:
		return
	GameState.start_gear_given = true
	var genre: String = RunGraph.type_label(int(game.type))
	var leftover: Array = []
	var names: Array = []
	# The kit is not a FIND, so a weapon in it is not rolled unidentified
	# (docs/players-design.md §5).
	GameState.granting_start_kit = true
	var kit: Array = GameState.roll_start_gear(int(game.type))
	GameState.granting_start_kit = false
	# The kit's scroll is handed over KNOWN (Traditional's Scroll of Identify), and
	# before it is named, so the log and the pack both call it by its name.
	var known: StringName = GameState.start_gear_scroll(int(game.type))
	if known != &"":
		ScrollSystem.identify(known, false)
	for entry in kit:
		names.append(LootSystem.display_name(entry))
		if not GameState.take_loot_entry(entry):
			leftover.append(entry)
	if not names.is_empty():
		GameLog.add("Starting gear (%s): %s." % [genre, ", ".join(names)], UITheme.GOLD)
	if not leftover.is_empty():
		_drops.on_loot_offered(leftover)
	var chest: int = GameState.start_gear_chest(int(game.type))
	if chest > 0:
		var items: Array = _drops.roll_chest(false, chest)
		if not items.is_empty():
			GameLog.add("Starting gear (%s): an item chest, pick 1 of %d." % [
				genre, items.size()], UITheme.GOLD)
			_drops.queue.append(_drops.rolled_drop(items))
			_drops.pump()
	_refresh_items()

# A CHARACTER'S STARTING CHOICE (GameState.pending_start_choices — Zagreus's
# "Choose 1 of 3 Random Weapons"): asked as the first game is set up, on the drop
# screen in pick-one mode, so the one taken lands in the pack and the rest go.
# Not gated on starting gear: it is the character's loadout, not the genre's kit.
func _offer_start_choices() -> void:
	var choices: Array = GameState.pending_start_choices.duplicate(true)
	GameState.pending_start_choices.clear()
	for offer in choices:
		if offer is Array and not (offer as Array).is_empty():
			GameLog.add("Starting loadout: choose 1 of %d." % (offer as Array).size(),
				UITheme.GOLD)
			_drops.offer_choice(offer)

# NIGHTMARE (Slay the Spire): the exact copies of the piece it destroyed, handed
# over as the next game starts. Into the pack where they fit; the rest are asked
# about on the drop screen, as starting gear's leftovers are, never lost.
func _grant_nightmare_copies() -> void:
	var copies: Array = GameState.take_nightmare_copies()
	if copies.is_empty():
		return
	var leftover: Array = []
	var counts: Dictionary = {}   # name -> copies, so two Nightmares read as two
	for entry in copies:
		var name: String = LootSystem.display_name(entry)
		counts[name] = int(counts.get(name, 0)) + 1
		if not GameState.take_loot_entry(entry):
			leftover.append(entry)
	var parts := PackedStringArray()
	for name in counts:
		parts.append("%d x %s" % [counts[name], name])
	GameLog.add("Nightmare: %s." % ", ".join(parts), UITheme.GOLD)
	if not leftover.is_empty():
		_drops.on_loot_offered(leftover)
	_refresh_items()

# WHAT STANDS ON THE BOARD, which is the node's kind and nothing else (§19.1).
#
# | Enemies  | 2 bodies | the game's enemy and one beside it |
# | Champion | 1 body   | a boss of the run's tier, alone    |
# | Event    | 0 bodies | the event is what is here           |
# | Shop     | 0 bodies | the shelf comes after the game      |
#
# All four are a real video game, which is why this only decides the BOARD: the
# shields, `games_played`, the ✓ Completed Game gate and the game's own loot are
# the same on every one of them, and they all live outside this function.
#
# The Champion's boss is rolled HERE rather than carried on the card, because
# `enemy` is whatever the offering advertised and the offering does not yet know
# about kinds. When the roster cannot supply a boss at all, the advertised enemy
# stands instead — an Amulet with an empty board would be the card telling
# a lie, and §19.1 would rather it told a smaller truth.
# WHETHER THIS SLOT IS THE AMULET'S, which stands a boss (§19.1, §19.10). Read off
# the SLOT rather than the game on it, so a transmuted Amulet card still holds
# its boss; falls back to the game's own id when there is no slot (the play_game
# detour and the tests commit a game without one).
func _committed_is_amulet(game: GameData) -> bool:
	if game == null:
		return false
	var slot := StringName(_chosen.get("slot", &""))
	return (slot if slot != &"" else game.id) == GameState.amulet_game_id

# THE BODY A CARD ADVERTISES. The Amulet stands a boss, so its card rolls the
# boss up front — the one the card shows is the one that walks on. It used to roll
# an ordinary enemy for every card and swap in a freshly rolled boss at the
# commit, so the card previewed a body that never arrived and hid the one that did.
func _roll_card_enemy(slot: StringName, type_key: StringName, tier: int) -> GoalEnemyData:
	if slot != &"" and slot == GameState.amulet_game_id:
		var boss: GoalEnemyData = GameLoop2.roll_boss(type_key, tier)
		if boss != null:
			return boss
	return GameLoop2.roll_enemy(type_key, tier)

func _commit_board(game: GameData, enemy: GoalEnemyData, tier: int) -> void:
	var type_key: StringName = GameLoop2.game_type_key(game)
	# A RIFT GAME's bodies hit twice as hard and pay twice over (docs/rifts-design.md
	# §6). Read off the SLOT: a rift Transmute has refilled is still a rift. Passed in because the run has not moved onto the slot yet (see pick).
	var slot := StringName(_chosen.get("slot", &""))
	var rift: bool = RunGraph.is_rift_game(slot if slot != &"" else game.id)
	if _committed_is_amulet(game):
		var boss: GoalEnemyData = enemy if enemy != null and enemy.is_boss() \
			else GameLoop2.roll_boss(type_key, tier)
		GameLoop2.choose_game(boss if boss != null else enemy, type_key, tier, false,
			true, rift)
	else:
		GameLoop2.choose_game(enemy, type_key, tier, true, true, rift)

# Say who else walked on with this game (§19.4). Called at each of the places a
# game is committed to, straight after choose_game, because the second body is
# the one thing about the board that the card could not tell you: it is rolled on
# arrival, so the player finds out here or not at all.
#
# It is a notification as well as a log line for that reason — it is the only
# body that appears without having been chosen, and a run of the log is not where
# a surprise should have to be noticed.
#
# The wording lost the word ESCORT with §19.4. There is no companion any more:
# every game stands two bodies and neither of them is attached to the other,
# so this says one walked on beside the first rather than that it came with it.
func _log_second_body() -> void:
	var second: GoalEnemyData = GameLoop2.second_body()
	if second == null:
		return
	var msg: String = "%s walked on too." % second.display_name
	GameLog.add(msg, UITheme.DANGER)
	Notifications.notify(msg, UITheme.DANGER)

# GO AND CHANGE YOUR TWITCH CATEGORY. Called at each of the same four places a
# game is committed to, straight after `_log_second_body`, because those are exactly
# the moments the stream starts showing a game its category no longer names.
#
# This build's whole loop is leaving the program to go and play a REAL game (§1),
# which makes a stale category a mistake with no symptom on this side of the
# screen: the run looks right, the overlay is correct, and the only thing that is
# wrong is the one thing the streamer cannot see from where they are sitting. It
# goes unnoticed for as long as the game takes.
#
# A NOTIFICATION AND NOT A MODAL. It is a chore, not a decision — there is
# nothing here to answer and nothing that should stop the run — so it takes the
# same transient channel the second body does. The game's name IS the category to set
# in the overwhelming majority of cases, so it is quoted rather than described.
#
# NOTHING HERE TALKS TO TWITCH. No token, no API, no network call; the program
# never learns whether the category was changed. Saying it out loud at the one
# moment it is wrong is the whole feature, and it is why this cannot get the
# answer wrong or leave a credential on disk.
func _remind_twitch_category(game: GameData) -> void:
	if game == null or not Settings.twitch_reminder:
		return
	var msg: String = "📺  Twitch category → %s" % game.display_name
	GameLog.add(msg, UITheme.ACCENT)
	Notifications.announce(msg, UITheme.ACCENT)

# The attempt tracker (§3): the player ticks this every time they LOSE a run of
# the game they're playing. THE TICK COSTS A TURN OF THE BOARD — the enemies
# swing and close in, which can kill — and it costs nothing else: the shields are
# armour now, not tries, so failing at a game does not thin the wall you are
# about to meet the stack with (GameLoop2.log_attempt).
#
# A turn is the same beat the end of a game plays, so it is watched the same way:
# the positions are snapshotted first, the loop resolves, and the board replays
# the strike and the advance out of the snapshot (animate_resolve). `_resolving`
# goes up BEFORE the tick rather than after, because a lethal turn queues the
# end-of-run screen from inside it and that screen has to wait for the blow that
# caused it to land.
func log_attempt() -> String:
	if not GameLoop2.can_log_attempt():
		return ""
	var before: Dictionary = _board.capture_positions() if _board != null else {}
	var hp_before: int = GameState.hp
	# …and the armour standing in front of it, so a blow the playback shows being
	# blocked can show the shield breaking (BattlefieldView.animate_resolve).
	var shields_before := Vector2i(GameState.shields, GameState.bonus_shields)
	# A lost run's spawn is a spawn event, so it can step the tier (and deal a
	# location) like any other: said the same way (_announce_difficulty_step).
	var tier_before: int = _current_tier()
	var board_before := Vector2i(GameLoop2.grid_cols(), GameLoop2.grid_rows())
	_resolving = true
	_attempt_resolve = true
	_hold_loop_refresh = true
	var cost: String = GameLoop2.log_attempt()
	_release_loop_refresh()
	if cost == "":
		_resolving = false
		_attempt_resolve = false
		return ""
	var game: GameData = _chosen.get("game")
	_announce_attempt_turn(game.display_name if game != null else "this game",
		GameLoop2.last_attempt_turn)
	if not GameLoop2.run_over:
		_announce_difficulty_step(tier_before, board_before)
	if GameLoop2.run_over:
		_phase = Phase.OVER
	_refresh()
	# Repaint first, then replay: the board is already in the state the turn left
	# it in, and the animation is how it got there (the same order report() uses).
	if _board != null:
		_hold_for_resolve(_board.animate_resolve(before, GameLoop2.last_attempt_turn, hp_before, shields_before))
	else:
		_resolving = false
		_attempt_resolve = false
	return cost

# What a lost run just did. Two facts, because they are the two the player has to
# act on: the board took a turn (which is the price of every tick from the first
# one), and this is what that turn did — the Health it took, the shields that
# stopped it, or the fact that nobody was in reach and they all merely walked,
# which is the version that reads as "nothing happened" if it isn't said.
func _announce_attempt_turn(game_name: String, res: Dictionary) -> void:
	var took: int = int(res.get("damage_taken", 0))
	var blocked: int = int(res.get("blocked", 0))
	var msg: String = "Lost a run of %s (attempt %d) — the enemies take a turn." % [
		game_name, GameLoop2.attempts()]
	if took > 0:
		msg += " They hit you for %d." % took
	elif blocked > 0:
		msg += " Your shields stopped it."
	elif not (res.get("attacks", []) as Array).is_empty():
		msg += " Nothing landed."
	else:
		msg += " Nobody was in reach — they all close a column."
	GameLog.add(msg, UITheme.DANGER)
	Notifications.notify(msg, UITheme.DANGER)

# --- escaping a game you can't beat ---------------------------------------
#
# Some games won't go down, and a run shouldn't end because one of them sat in
# the way. The player may walk away from the game in play without beating it,
# AT ANY TIME: the door is always open, and what keeps it honest is its PRICE.
#
# Escaping ends the game the way handing it in does — the end of the game fills
# the board (§19.5) — and it costs more on both counts that matter:
#
#   * THE BOARD: the Amulet pressure's bodies PLUS ONE, always. A hand-in only
#     adds the one when nothing went down; an escape adds it even after a kill,
#     so walking out is never cheaper than finishing (GameLoop2.end_of_game_price).
#   * THE REWARD: no report chest (the kill scaling only pays a win, §8.2), no
#     beat on the record, and a `game beaten` goal ticked on the checklist is
#     dropped rather than honoured. Loot already lying on the floor, and a boss's
#     own chest, are drops rather than the report's reward — they stay yours.
#
# The door used to be LOCKED behind three gates — an enemy's hit, three bodies
# down, or five lost runs — because escaping used to cost the board nothing it
# was not already owed. It costs bodies now, so the gates had nothing left to
# guard, and a price you can read beats three rules you have to satisfy.
#
# Where it PARTS from a missed report is the item trigger: the "after beating a
# game" items fire on any game FINISHED, win or lose, and an escape is the one
# report that doesn't fire them. Neither one banks a beat — beaten means won (see
# report) — so an escape and a miss are alike in earning no repeat-beat Dash, no
# Atlas mark and no movement in either beaten tally.
# The door out of the game in play. It opens after GameLoop2.escape_after_lost_runs()
# lost runs OF THIS GAME (three, or one at a Traditional game, where a run can be
# an evening) — every game starts the count again at zero — so escaping is
# what you do with a game you have tried and cannot beat, not with one you would
# rather not try. A teleport is not the door and does not ask (escape_game's
# `force`).
func can_escape() -> bool:
	return _phase == Phase.PLAYING and not _chosen.is_empty() and not GameLoop2.run_over \
		and escape_runs_to_go() <= 0

# Lost runs still needed before the door opens; 0 once it is open.
func escape_runs_to_go() -> int:
	return maxi(GameLoop2.escape_after_lost_runs() - GameLoop2.attempts(), 0)

# The line under the button: while the door is shut, what opens it ("Unlocks after
# 3 lost runs — 2 to go"); once it is open, its price ("Leave now: 3 enemies walk
# on, no chest."). Empty when there is no game in play to walk out of.
func escape_hint_text() -> String:
	if _phase != Phase.PLAYING or _chosen.is_empty() or GameLoop2.run_over:
		return ""
	var to_go: int = escape_runs_to_go()
	if to_go > 0:
		var gate: int = GameLoop2.escape_after_lost_runs()
		# FEW WORDS (the owner, 18 Nov 2026: "the least amount of words on screen
		# while it still making sense"): the count is the news; the gate it counts
		# toward is on the hover (escape_hover).
		return "Opens in %s" % [Plural.count(to_go, "more lost run")]
	var price: Dictionary = GameLoop2.end_of_game_price(true)
	var bodies: int = int(price["bodies"])
	if bodies <= 0:
		return "Leave now: no chest."
	return "Leave now: %s walk%s on, no chest." % [
		RunDifficulty.bodies_text(bodies), "s" if bodies == 1 else ""]

# The Escape button's hover: what the door is, what opens it, what it costs.
func escape_hover() -> Dictionary:
	var to_go: int = escape_runs_to_go()
	var lines: Array = []
	if to_go > 0:
		var gate: int = GameLoop2.escape_after_lost_runs()
		lines.append("Opens after %s of this game — %d to go." % [
			Plural.count(gate, "lost run"), to_go])
	var owed: int = int(GameLoop2.end_of_game_price(true)["bodies"])
	if GameLoop2.defeated_this_game > 0:
		lines.append("You beat a goal here, so it costs only what ending the game does: %s."
			% RunDifficulty.bodies_text(owed))
	else:
		lines.append("With no goal beaten here it costs %s; beat one first and it costs no more than finishing."
			% RunDifficulty.bodies_text(owed))
	lines.append("No chest, no event, and the game isn't beaten.")
	return {
		"title": "Escape this game",
		"accent": UITheme.ACCENT,
		"lines": lines,
		"note": "What is already on the board follows you out.",
	}

# Whether the game in play is one this RUN has already beaten — won, with the
# goal met (see report(): "beaten means won").
#
# Run-scoped, not lifetime, and that is the point. A win in some run last week is
# not a fact about this one: the character is different, the board is different,
# and the shields this game grants have to be spent again either way. What the
# free escape is for is the REPEAT — the game already cleared earlier in this same
# run, the one the offering flags with ⚡ +1 DASH — because that is the card the
# run cannot make interesting a second time and the one it is pure grind to be
# held at.
func beaten_this_run() -> bool:
	var game: GameData = _chosen.get("game")
	return game != null and GameState.has_beaten_game(game.id)

# Leave the game in play. Whatever else the checklist has ticked still stands —
# a follower's goal you did clear, a level-up you did earn — because those are
# separate honour-system claims; escaping only answers the main goal, and it
# answers no.
#
# `force` skips the phase check and nothing else — every teleport off a game in
# play passes it.
# `free_exit` is the teleport's door (loot_teleport): the run is not walking out,
# it is being pulled out, so the end of the game stands nobody up (§19.5) — the
# loot already paid for the door. It changes nothing else — the game is still
# uncredited, the evening is still spent.
func escape_game(force: bool = false, free_exit: bool = false) -> void:
	if not force and not can_escape():
		return
	# Even forced, there has to BE a game in play to walk out of; report() would
	# refuse below anyway, and this keeps the log from announcing an escape that
	# never happened.
	if _phase != Phase.PLAYING or _chosen.is_empty() or GameLoop2.run_over:
		return
	var game: GameData = _chosen.get("game")
	var game_name: String = game.display_name if game != null else "this game"
	var tries: int = GameLoop2.attempts()
	var msg: String = ("Escaped %s." % game_name if tries == 0
		else "Escaped %s after %s." % [
			game_name, Plural.count(tries, "lost run")])
	# Walking away ENDS the game, so the board fills behind you (§19.5) — the
	# pressure's bodies and one more, kill or no kill. Said out loud, because "I
	# escaped and then three enemies walked on" is otherwise a surprise rather than
	# a price.
	#
	# A TELEPORT IS THE EXCEPTION, and it is the door that makes it one. An ordinary
	# escape is the player deciding to leave; a teleport is a piece of loot picking
	# the run up and putting it somewhere else, and it was already paid for — with
	# the scroll, or with the pill. So the pull stands nobody up and says so.
	var owed: int = int(GameLoop2.end_of_game_price(true)["bodies"])
	if free_exit:
		if owed > 0:
			msg += " You are pulled out before anything can follow."
	elif owed > 0:
		msg += " %s walk%s on behind you." % [
			RunDifficulty.bodies_text(owed), "s" if owed == 1 else ""]
	GameLog.add(msg, UITheme.ACCENT)
	Notifications.notify(msg, UITheme.ACCENT)
	report(false, null, true, free_exit)

# Dash (§4): a TOTAL select — bypass the limited offering and show every connected
# game so the player can move to any of them. Spends one dash charge on the pick.
func dash() -> void:
	if _asking_return():
		return
	if _phase != Phase.SELECT or GameState.dash_charges <= 0 or _dash_mode:
		return
	# NOTHING LEFT TO DASH TO: every connected game bashed, or only rifts (which a
	# Dash never lists). Opened anyway it was an empty list with the offering's own
	# cards — a Rift Key's included — put away behind it until Cancel: the test bot
	# found it at a rift game whose one neighbour it had bashed (5 Dec 2026).
	if dash_total() == 0:
		var msg: String = "Nothing connected to here is left to Dash to."
		GameLog.add(msg, UITheme.DANGER)
		Notifications.notify(msg, UITheme.DANGER)
		return
	# A Dash and an armed verb are three answers to the same question, so opening
	# one puts the others down.
	_armed_verb = &""
	_dash_mode = true
	# A fresh panel every time: a search left over from the last Dash would be a
	# silently shortened offering, which is the one thing an offering must not be.
	_reset_dash_filters()
	_build_choices()
	_rebuild_dash_bar()
	_refresh()

func cancel_dash() -> void:
	if not _dash_mode:
		return
	_dash_mode = false
	_reset_dash_filters()
	_build_choices()
	_rebuild_dash_bar()
	_refresh()

# --- Bash and Transmute, armed and aimed (§4) --------------------------------
#
# The verbs the offering's chips fire. Arming is free and cancelling costs
# nothing: the charge is spent by the CLICK ON A CARD (see `open_choice`), not by
# pressing the chip, so a player who arms Bash to see what it would do and then
# changes their mind is out nothing at all.

# Arm `verb` (&"bash" / &"transmute"), or disarm it if it is already the one up —
# pressing the chip a second time is the obvious way to put it down, and it is
# what the player will try before finding Cancel.
func _arm_verb(verb: StringName, charges: int) -> void:
	if _asking_return() or _phase != Phase.SELECT:
		return
	if charges <= 0 or _choices.is_empty():
		return
	# A verb and a Dash cannot both be up; arming either lowers the other. Lowering
	# a Dash means REDRAWING the offering, not just clearing the flag — a dash is
	# showing every connected game, and aiming a Bash at that wider set would let a
	# card be destroyed that was never on the table. The rebuild is what puts the
	# ordinary three back, and it clears `_armed_verb` on the way through
	# (_build_choices), so the arming happens after it.
	var want: StringName = &"" if _armed_verb == verb else verb
	if _dash_mode:
		_dash_mode = false
		_build_choices()
	_armed_verb = want
	_refresh()

func arm_bash() -> void:
	_arm_verb(&"bash", GameState.bash)

func arm_transmute() -> void:
	_arm_verb(&"transmute", GameState.transmute)

# Public, because three different things put an armed verb down: its own Cancel
# button, arming something else, and the offering changing under it (a scramble,
# a report, a pick) — an aim held over a card that is no longer on the table is
# an aim at nothing.
func cancel_verb() -> void:
	if _armed_verb == &"":
		return
	_armed_verb = &""
	_refresh()

# Which verb is aiming right now, for the offering and for a test. &"" when none.
func armed_verb() -> StringName:
	return _armed_verb

# Scramble (§4, granted by the D6): spend a charge to REROLL THE OFFERING — the
# games filling the three (or more, with a game_choices bonus) slots are drawn
# again from the reachable neighbours, each with a freshly-rolled goal-enemy. At a
# node with no more neighbours than the cap the slots can't change, so the reroll
# lands entirely on the enemies behind them; either way a scramble always changes
# what you're being offered. Returns true when a charge was spent.
func scramble() -> bool:
	if _asking_return():
		return false
	if _phase != Phase.SELECT or GameState.scramble <= 0 or _choices.is_empty():
		return false
	GameState.scramble -= 1
	_scramble_salt += 1
	# A transmute is pasted onto the NODE, not onto an offering, so re-drawing the
	# cards leaves it in place — the spot still plays the game you pasted there.
	_build_choices()
	GameLog.add("Scrambled the offering — %s to choose from." % Plural.count(
		_choices.size(), "new game"),
		Color(0.6, 0.75, 1.0))
	_refresh()
	return true

# --- the map ---------------------------------------------------------------
#
# "Map" means the STAR CHART with the route on it, and a movable window over the
# top holding the same route as a ladder of decisions. One route, drawn twice:
# the chart says where in the 751 games this corridor actually runs, the ladder
# says what the next three choices are. They're wired together — clicking a game
# on the ladder flies the chart to it, and the ladder's ⌖ button puts the whole
# corridor back in frame — and the window drags out of the way by its header,
# since the sky underneath stays live.

# NO STAR CHART IN A RUN, FOR NOW (the owner, 18 Nov 2026: "lets take the atlas
# out of the in run game for now, i think the optimal path works and also i have
# a different idea for a map"). Every door to the map from the run page — the
# header's Map, the offering's Optimal Path, a card's preview — opens the ladder
# alone, and the window does not offer to raise the chart. The Atlas itself is
# untouched and still opens from the Collection. One switch, so turning it back
# on is this line.
#
# THE MAP IS BACK, AS THE OTHER HALF OF A TOGGLE (the owner, 20 Nov 2026: "lets
# add the map and have a prominent toggle from optimal to full"). This switch
# still keeps the chart from opening UNDER the ladder; instead the ladder window
# carries an "Optimal path | Full map" toggle on top, and Full opens the owner's
# drawn map on its own (`open_full_map`), with the same toggle to come back.
const RUN_ATLAS := false

# The run's own map: from where the player stands to the Amulet, with the games
# currently on offer flagged.
func open_map() -> Node:
	var choice_ids: Array = []
	# ONLY WHILE THE OFFERING IS UP. `_choices` is not cleared when a game is
	# committed to — the play panel is built off it — so flagging it unconditionally
	# would have the header's mid-game map star three games that are no longer on
	# offer, on a screen whose whole question is where you go NEXT.
	if _phase == Phase.SELECT:
		for c in _choices:
			choice_ids.append(c["slot"])
	var opts: Dictionary = {"to_full": func(): open_full_map()}
	_rank_into(opts)
	return _open_route_map(GameState.current_game_id, choice_ids, opts)

# THE OPTIMAL PATH, and only that: the ladder window with no star chart under it.
#
# This is what the offering's own button opens, and it is the other half of a
# split the page used to fudge. `🗺 Map` and this one were the same call, so two
# buttons a few hundred pixels apart — one in the pinned header, one in the
# offering's heading — both raised the whole 865-star Atlas, and the ladder that
# actually answers "where does this road go" arrived as a window on top of it.
# The header's Map is the door to the sky; this is the door to the route. They
# are different questions and they now open different things, and the button says
# which one it is rather than both saying `Map`.
func open_optimal_path() -> Node:
	# While the offering is up, the offering's own window IS the Optimal Path.
	if _offer_path_wanted():
		set_offer_path_hidden(false)
		_render_offer_path()
		return offer_path()
	var choice_ids: Array = []
	if _phase == Phase.SELECT:
		for c in _choices:
			choice_ids.append(c["slot"])
	var opts: Dictionary = {"chart": false, "to_full": func(): open_full_map()}
	_rank_into(opts)
	return _open_route_map(GameState.current_game_id, choice_ids, opts)

# WHILE THE OFFERING IS UP, the Optimal Path compares the cards (the owner, 14 Dec
# 2026): a list of the offered games ranked by how far each leaves you from the
# Amulet, beside the map of the best road (RunMapModal's ranked view). A click on
# a row draws that game's road; the drawn one carries Travel, which is `pick`.
# Not for the go-back question, whose two cards are not a routing choice.
func _rank_into(opts: Dictionary) -> void:
	if _phase != Phase.SELECT or _asking_return() or GameState.goal_game_id() == &"":
		return
	var rows: Array = _ranked_rows()
	if rows.size() < 2:
		return
	opts["choices"] = rows
	opts["travel"] = func(i: int): pick(i)
	opts["inventory"] = func(): return peek_inventory()

# The offered games as the ranked map reads them: where each sits in the offering,
# its distance to the Amulet, and the Shields and pace its card quotes.
func _ranked_rows() -> Array:
	var rows: Array = []
	for i in range(_choices.size()):
		var c: Dictionary = _choices[i]
		var amulet: bool = bool(c.get("amulet", false))
		rows.append({
			"slot": StringName(c["slot"]),
			"index": i,
			"steps": 0 if amulet else steps_to_amulet(StringName(c["slot"])),
			"amulet": amulet,
			"shields": GameLoop2.shields_for_game(c["game"]) if c.get("game") != null else 0,
			"shield_color": SHIELD_BLUE,
			"pace": turn_note(c),
		})
	return rows

# The same map for a game you have NOT taken: the optimal road to the Amulet as
# it would stand if you picked this card. Every offered game carries an
# `→ Optimal Path` button above its cover, because the whole decision is a
# routing decision and it
# shouldn't have to be made from a single distance number.
#
# The START PICKER's map is the LADDER ALONE — no star chart under it.
#
# It used to withhold the destination as well, which is over: the Amulet is named
# here like everywhere else (amulet_name). What it still withholds is the SKY. The
# question being asked on that panel is "which of these three roads do I want",
# and the answer to it is the ladder: seven rungs, in order, with the branch
# points on them. Raising the whole 852-star chart to answer it hands the player a
# galaxy to pan around before they have taken a single step — and the panel behind
# is the one screen where there is nothing on the chart to orient by, since the
# run has no position yet. The chart is one button away on the window itself
# (✦ Star chart) for anyone who wants it.
func preview_map(game_id: StringName) -> Node:
	if game_id == &"" or GameState.goal_game_id() == &"":
		return null
	var game: GameData = Data.get_game(game_id)
	var opts: Dictionary = {
		"preview": true,
		"chart": _phase != Phase.START_SELECT,
		# SHORT ON PURPOSE. The window shrinks to the width of the ladder it is
		# drawing, floored at 380px (`RunMapModal._fit_panel`), and a single-file
		# route sits on that floor — where the title has about 200px and clips to an
		# ellipsis. The game is named in the note directly under this ("The shortest
		# route to the Amulet if you take X"), so the title does not have to spend a
		# truncated line repeating it.
		"title": "→  Optimal Path",
	}
	# Opened FROM the start screen, it has to come up above it: that screen is a
	# full page on its own layer, and a window at the default 130 would open
	# perfectly underneath it and never be seen.
	if _start_picker != null and is_instance_valid(_start_picker):
		opts["layer"] = StartPicker.MODAL_LAYER
	elif _phase != Phase.START_SELECT:
		opts["to_full"] = func(): open_full_map(game_id)
	return _open_route_map(game_id, [], opts)

# THE FULL MAP (the owner, 20 Nov 2026: "lets add the map and have a prominent
# toggle from optimal to full"): the owner's drawn map, whole, with the run's
# route on it and nothing floating over it. Reached from the toggle on the
# Optimal Path window, and its own toggle goes back. `preview` routes it from a
# game being considered, as the window it came from did. Public for the tests.
func open_full_map(preview: StringName = &"") -> Node:
	_dismiss_route_map()
	if load(MAP_VIEW_SCRIPT).load_drawn_map() == null:
		return null
	var atlas = load(MAP_VIEW_SCRIPT).new()
	if preview != &"":
		atlas.preview_origin = preview
	atlas.to_optimal = func():
		if preview != &"":
			preview_map(preview)
		else:
			open_map()
	add_child(atlas)
	_route_atlas = atlas
	atlas.finished.connect(func():
		if _route_atlas == atlas:
			_route_atlas = null)
	atlas.frame_trail.call_deferred()
	return atlas

func _open_route_map(origin: StringName, choice_ids: Array, options: Dictionary) -> Node:
	# One map at a time, and the run holds the handle to it (_dismiss_route_map).
	# Opening a second over the first used to be possible and left the older one
	# stranded underneath with no way back to it.
	_dismiss_route_map()
	var opts: Dictionary = options.duplicate()
	var wants_chart: bool = RUN_ATLAS and bool(opts.get("chart", true)) \
		and load(MAP_VIEW_SCRIPT).load_drawn_map() != null
	opts["offer_chart"] = RUN_ATLAS
	opts.erase("chart")
	if wants_chart:
		var atlas = load(MAP_VIEW_SCRIPT).new()
		# A preview routes the sky from the game being considered rather than from
		# where the player stands, so the corridor drawn on the chart is the one
		# the card is offering.
		if bool(opts.get("preview", false)):
			atlas.preview_origin = origin
		add_child(atlas)
		opts["atlas"] = atlas
		_route_atlas = atlas
		var modal = load(RUN_MAP_MODAL_SCRIPT).new()
		# Mounted UNDER the chart, so closing the chart takes its window with it.
		# The window frames the route on the chart itself, once it knows how much
		# of the sky it's covering.
		modal.start(atlas, origin, GameState.goal_game_id(), choice_ids, opts)
		_hold_route_map(modal)
		return modal
	var solo = load(RUN_MAP_MODAL_SCRIPT).new()
	solo.start(self, origin, GameState.goal_game_id(), choice_ids, opts)
	_hold_route_map(solo)
	return solo

# Remember the open map, and forget it again when it closes on its own terms —
# its own Close, the chart's Close, or the Escape that takes either. Without the
# `finished` hook the run would hold a freed window and `_dismiss_route_map`
# would be closing something that had already gone.
func _hold_route_map(modal) -> void:
	_route_map = modal
	modal.finished.connect(func():
		if _route_map == modal:
			_route_map = null
			_route_atlas = null)

# --- routing: how each offered card sits relative to the Amulet -------------
#
# Distances to the Amulet over the map AS IT STANDS — the same map the Optimal
# Path is layered from (RunGraph.open_path_dag), so a card's badge and the map it
# opens can never disagree. A BASHED GAME IS NOT A WAY THROUGH (the owner, 11 Dec
# 2026): it is never offered again, so a road through it is one the run cannot
# walk — and the AMULET PRESSURE counts the same map (GameLoop2.hops_to_amulet),
# so a card's badge and its pace row are read off one distance.
# Re-read with each offering, so a change of amulet or game filter is picked up,
# and after any bash, so the cards still on the table re-count at once.
func _rebuild_amulet_distances() -> void:
	_amulet_dist = {}
	_amulet_dist_bashes = GameLoop2.bashed.size()
	if GameState.goal_game_id() == &"":
		return
	_amulet_dist = RunGraph.open_distances(GameState.goal_game_id(), GameState.current_game_id)

# Hops from `game_id` to the Amulet over games still standing, or -1 when no
# such route reaches it.
func steps_to_amulet(game_id: StringName) -> int:
	if game_id == &"":
		return -1
	if _amulet_dist.is_empty() or _amulet_dist_bashes != GameLoop2.bashed.size():
		_rebuild_amulet_distances()
	if not _amulet_dist.has(game_id) and _key_cards.has(game_id):
		# A Rift Key card's game is not on the map until it is opened: it is one hop
		# short of where its rift leads.
		var on: int = steps_to_amulet(StringName(_key_cards[game_id]))
		return on + 1 if on >= 0 else -1
	return int(_amulet_dist[game_id]) if _amulet_dist.has(game_id) else -1

# What a card is, as a route: is it the Amulet, does it step toward it, or does
# it cost you ground? Returned as {"text", "color", "tip"} so the card and its
# tests read the same words.
func route_note(choice: Dictionary) -> Dictionary:
	var slot: StringName = choice.get("slot", &"")
	if bool(choice.get("amulet", false)):
		return {
			"text": "🏠 HOME — the run ends here" if GameState.carrying_amulet \
				else "🏆 THE AMULET — the run ends here",
			"color": UITheme.GOLD,
			"tip": "Beat this game's goal and you win the run.",
		}
	var here: int = steps_to_amulet(GameState.current_game_id)
	var there: int = steps_to_amulet(slot)
	if there < 0:
		return {
			"text": "⛔ No route to %s" % GameState.goal_word(),
			"color": UITheme.DANGER,
			"tip": "Nothing connects this game to %s any more." % GameState.goal_word(),
		}
	var steps: String = Plural.count(there, "step")
	if here >= 0 and there < here:
		return {
			"text": "★ OPTIMAL — %s left" % steps,
			"color": UITheme.SUCCESS,
			"tip": "On a shortest path: taking this leaves %s to %s." % [steps,
				GameState.goal_word()],
		}
	if here >= 0 and there == here:
		return {
			"text": "→ Sideways — still %s" % steps,
			"color": UITheme.TEXT_DIM,
			"tip": "No closer, no further: %s to %s either way." % [steps,
				GameState.goal_word()],
		}
	var lost: int = there - here if here >= 0 else 0
	return {
		"text": "↩ Detour +%d — %s left" % [lost, steps],
		"color": UITheme.ACCENT,
		"tip": "This walks away from %s: %s left instead of %d." % [
			GameState.goal_word(), steps, maxi(here - 1, 0)],
	}

# What taking this card does to the AMULET PRESSURE (§7.4). The route badge above
# says how much ground a card gives or takes; this says what that ground costs,
# because the two are the same decision: every step toward the Amulet is a step
# toward more bodies walking on every time a game ends.
#
# Out in the wilds that price is zero — finish a game there with a body down and
# nobody walks on. So the card is quoting what this stretch of road charges on
# top of the defeated-nothing and escape surcharges, which are the player's own.
#
# Returned as {"text", "color", "tip", "bodies"} — same shape as route_note.
# `bodies` is there so a caller (and a test) can ask the number without parsing
# the sentence.
func turn_note(choice: Dictionary) -> Dictionary:
	var here: int = steps_to_amulet(GameState.current_game_id)
	var there: int = steps_to_amulet(choice.get("slot", &""))
	# The Amulet card ends the run on the spot: nothing walks on after it, and
	# warning about bodies there would just be alarming.
	if bool(choice.get("amulet", false)):
		there = 0
	var now: int = RunDifficulty.pressure_for_hops(here)
	var then: int = RunDifficulty.pressure_for_hops(there)
	var color: Color = RunDifficulty.band_color(then)
	var tip: String = ("Standing there, every game that ends stands up %s at the back.\n\n%s"
		% [RunDifficulty.bodies_text(then), RunDifficulty.ladder_text(then)])
	if bool(choice.get("amulet", false)):
		return {"text": "", "color": color, "tip": tip, "bodies": then}
	# NOTHING TO WARN ABOUT IS NOTHING TO SAY. A card whose road stands nobody up
	# drops the row entirely — including the case where backing off is what bought
	# the zero, which reads as good news and is still not a warning. Seeing a pace
	# row at all means the same thing every time: games there fill the board.
	if then <= 0:
		return {"text": "", "color": color, "tip": tip, "bodies": then}
	if then > now:
		return {
			"text": "☠ Pressure rises — %s per game" % RunDifficulty.bodies_text(then),
			"color": color, "bodies": then,
			"tip": "Closing on %s fills the board faster: %s a game here, %s there.\n\n%s"
				% [GameState.goal_word(), RunDifficulty.bodies_text(now), RunDifficulty.bodies_text(then),
					RunDifficulty.ladder_text(then)],
		}
	if then < now:
		return {
			"text": "☠ Pressure eases — %s per game" % RunDifficulty.bodies_text(then),
			"color": color, "bodies": then,
			"tip": "Backing off slows the board down: %s a game here, %s there.\n\n%s"
				% [RunDifficulty.bodies_text(now), RunDifficulty.bodies_text(then),
					RunDifficulty.ladder_text(then)],
		}
	return {
		"text": "☠ Still %s per game" % RunDifficulty.bodies_text(then),
		"color": UITheme.TEXT_DIM, "bodies": then, "tip": tip,
	}

# Spend the carried piece of loot at index `idx` (the loot window's Use button).
# Opens the one modal both kinds share, which consumes the entry, resolves it
# through its own system and fires Echo Chamber's copies (§4.1 / §4.3).
#
# ONE ENTRY POINT for scrolls and pills alike: the echo means using either kind
# can replay the other, so a path that only knew about scrolls would drop half of
# what its own use just did.
func use_loot(idx: int) -> Node:
	if not put_away_pending_use():
		return null
	# A CHEST carried in the pack opens where you stand (ChestLoot), mid-game too.
	if idx >= 0 and idx < GameState.loot_items.size() \
			and ChestLoot.is_chest(GameState.loot_items[idx]):
		return open_carried_chest(idx)
	var modal = load(LOOT_USE_MODAL_SCRIPT).new()
	modal.finished.connect(_refresh)
	modal.start(self, idx, self)
	return modal

# Open the chest at `idx` in the pack: it leaves the pack, pays its gold and asks
# which relic to take. Public for the tests. Returns the chest's modal.
func open_carried_chest(idx: int) -> Node:
	if idx < 0 or idx >= GameState.loot_items.size() \
			or not ChestLoot.is_chest(GameState.loot_items[idx]):
		return null
	var chest: Dictionary = GameState.loot_items[idx]
	GameState.remove_loot_at(idx)
	_refresh()
	var over: bool = _post_screen != null and is_instance_valid(_post_screen)
	return ChestLoot.open(self, chest,
		UITheme.Layer.POST_COMBAT_CARD if over else UITheme.Layer.DROP,
		func():
			_refresh()
			autosave())

# The old name for it, kept because the scroll panel's tests and DevTools' grant
# path both say "read the scroll at this index" and mean exactly this.
func read_scroll(idx: int) -> void:
	use_loot(idx)

# A piece of loot asked to MOVE you (§4.1 Scroll of Teleportation, §4.3
# Telepills). Two shapes of landing zone, and the difference is the whole reason
# the horse dose is worth the 5% roll:
#
#   spread — a band around where you STAND: ~the same distance from the Amulet as
#            you already are, ±spread. Wherever you were in the run, you are still
#            about that far from the end of it.
#   amulet — a band around the AMULET itself, min..max steps out, regardless of
#            where you were. This is the only movement in the game that can drop
#            you next to the goal, which is why it is spelled as its own word
#            rather than as a `spread` with a big number.
#
# Both exclude the current game and the Amulet, and both fall back to any
# reachable node when their band is empty.
#
# IT ANSWERS IN WORDS, and the caller says them. A teleport is the one op on either
# consumable that resolves nowhere near the system that owns it — `read_scroll` and
# `take_pill` hand back a REQUEST and are finished — so the line that says where
# you ended up can only come from here. Returning it rather than only logging it is
# what lets the use modal's outcome screen report a Telepill at all: without it,
# the one piece of loot that moves you was also the one that said nothing about
# what it just did (see LootUseModal._do_teleport). "" means it never fired.
# The teleport had nowhere to put you. One sentence, and which one depends on
# whether an escape was bought on the way in: a fizzle after an escape is not a
# no-op, and a player told only "nothing happened" over a board that just took
# its turns has been told the wrong thing.
func _nowhere_to_go(escaped_out: bool) -> String:
	if escaped_out:
		return "You walk out of the game — but the teleport fizzles, and you stay put."
	return "The teleport fizzles — nowhere to go."

func loot_teleport(req: Dictionary) -> String:
	# A GAME IN PLAY IS ESCAPED, NOT A REASON TO FIZZLE. This used to return ""
	# mid-game on the grounds that moving the run while the player is halfway
	# through a game is not a thing the loop can mean. It is — it is called
	# escaping, the loop has had a word for it since it shipped, and walking out
	# of a game you cannot beat is the most useful moment a teleport will ever
	# have. So the teleport takes the way out on the player's behalf and then
	# moves them.
	#
	# IT GOES THROUGH THE ESCAPE, with `force` for good measure. What it does NOT
	# discount is everything the escape costs you on the far side: the
	# board you leave still follows you, and the game is still not credited. You
	# are buying the exit, not a pardon.
	#
	# What it DOES waive is the end-of-game spawn (§19.5). That is the price of
	# ENDING A GAME, and being yanked off one by a scroll is not ending it — see
	# `escape_game`'s `free_exit` for the whole of the reasoning.
	#
	# Both consumables that teleport come through here (Scroll of Teleportation
	# and the Telepill), so both escape. One rule for moving the run off a game.
	var escaped_out: bool = false
	if _phase == Phase.PLAYING:
		var leaving: GameData = _chosen.get("game")
		escape_game(true, true)
		# escape_game refuses on an empty _chosen; only claim the escape if the
		# phase actually moved, or a fizzle below would report one that never was.
		escaped_out = _phase != Phase.PLAYING
		# The way out can be the thing that kills you: escaping resolves the board,
		# and the turns it hands over are real. A run that ended on the way out has
		# nowhere to be teleported to, and the escape's own line is the last word.
		if GameLoop2.run_over or _phase == Phase.OVER:
			return "You escape %s — but you do not get out." % (
				leaving.display_name if leaving != null else "the game")
	# THE TWO "NO MAP TO MOVE ON" EXITS ALSO HAVE TO CARRY THE ESCAPE. "" is this
	# function's word for "it never fired", and the use screen turns it into "it
	# fizzles — you do not move" — which after an escape is a lie by omission: the
	# game WAS walked out of and the board took its turns for it.
	var amulet: StringName = GameState.goal_game_id()
	if amulet == &"":
		return _nowhere_to_go(escaped_out)
	var cur: StringName = GameState.current_game_id
	if not RunGraph.bfs_distances(amulet).has(cur):
		return _nowhere_to_go(escaped_out)
	var dist: Dictionary = RunGraph.open_distances(amulet, cur)
	var pool: Array = loot_teleport_pool(req)
	if pool.is_empty():
		var fizzle: String = _nowhere_to_go(escaped_out)
		GameLog.add(fizzle, Color(0.61, 0.35, 0.71))
		return fizzle
	var dest: StringName = pool[_rng.randi() % pool.size()]
	var g: GameData = Data.get_game(dest)
	# HOW FAR OUT IT PUT YOU, not only where. Distance from the Amulet is the fact
	# the whole op is about — `spread` keeps you about where you were and `amulet`
	# is the one move in the game that can drop you on the doorstep — and a landing
	# reported as a game's name alone is the half that doesn't say which happened.
	var landed := "Teleported to %s — %s from %s." % [
		g.display_name if g != null else String(dest),
		Plural.count(int(dist.get(dest, 0)), "step"), GameState.goal_word()]
	# Said on the outcome screen as well as in the log, because escaping is the
	# expensive half of what just happened and the modal only ever shows this
	# string. escape_game's own line went to the log and the notification toast;
	# this is the reader's copy of it, on the screen they are actually looking at.
	if escaped_out:
		landed = "You walk out of the game. " + landed
	GameLog.add(landed, Color(0.61, 0.35, 0.71))
	# AND YOU ARE PLAYING IT. A teleport puts you somewhere, and being somewhere
	# means the game that is there — it is not a free re-roll of the offering (see
	# arrive_at_game). The line above rides onto the card that opens over the board,
	# so the player reads where they landed before they meet what is on it.
	# A teleport is the run going somewhere else, so the Full Inventory goes too.
	if full_inventory_open():
		_full_inventory.close()
	arrive_at_game(dest, landed)
	return landed

# Where a teleport of this kind may land. Counted over the games still STANDING,
# as every other distance to the Amulet is (`_rebuild_amulet_distances`): a game
# cut off by bashed ones is not on the list, because there is no way on from it.
# The test bot was put down on one whose every neighbour it had bashed earlier,
# and played it into an empty offering (29 Dec 2026).
func loot_teleport_pool(req: Dictionary) -> Array:
	var amulet: StringName = GameState.goal_game_id()
	var cur: StringName = GameState.current_game_id
	var dist: Dictionary = RunGraph.open_distances(amulet, cur)
	# Standing somewhere cut off is what a teleport is for: "about as far out" is
	# then read off the whole map.
	var cur_d: int = int(dist.get(cur, RunGraph.bfs_distances(amulet).get(cur, 0)))
	var to_amulet: bool = String(req.get("dir", "same")) == "amulet"
	var spread: int = int(req.get("spread", 1))
	var near: int = int(req.get("min", 1))
	var far: int = int(req.get("max", 3))
	var band: Array = []
	var any: Array = []
	for gid in dist.keys():
		# Never into a rift (docs/rifts-design.md §7): a teleport lands on the map.
		if gid == cur or gid == amulet or GameLoop2.is_bashed(gid) or RunGraph.is_rift_game(gid):
			continue
		any.append(gid)
		var d: int = int(dist[gid])
		if to_amulet:
			if d >= near and d <= far:
				band.append(gid)
		elif absi(d - cur_d) <= spread:
			band.append(gid)
	return band if not band.is_empty() else any

# Report the outcome of actually playing the chosen game (the honour-system
# self-report). `fulfilled` is the list of enemy instances whose goals you
# cleared this game (§2) — every body on the board is a candidate, the ones that
# walked on when you took this game included — and each is hit, defeated and
# dropping at 0 Health. When null the ticked checkboxes are read from the play
# panel. Resolves the loop, advances the difficulty clock, then rebuilds the next
# offering.
#
# `escaped` marks the report as WALKING AWAY (escape_game) rather than finishing:
# the board still resolves and the run still moves on, but the game is not
# credited as beaten — see the `if not escaped` block below for exactly what that
# withholds.
# `beaten` is the honour-system answer to the only question this app actually
# What "✓ Completed Game" actually presses: the confirm, with the WINNING-RUN
# REVIEW on it (ReportChecklist.winning_run_review).
#
# Every other row on the checklist asks its own "did you really?" at the moment it
# is ticked, because that is the moment it resolves. The winning-run rows — the
# player's standing status goals and the character's level-up — resolve HERE and
# nowhere else: they have been armed and disarmed all game with nothing happening,
# and this button is the one irreversible thing about them. So they get their
# safeguard here, at the moment that is final for them, with the box still
# changeable and the NOTE about how it went asked for beside it.
#
# The panel is wide (REVIEW_PANEL_W) because a note field beside a wrapped goal
# line does not fit ConfirmPanel's own 460, and it says both halves of what
# pressing Yes means: the game is reported, and these claims go in with it.
const REVIEW_PANEL_W := 780

func confirm_completed_game() -> void:
	if _phase != Phase.PLAYING or _chosen.is_empty():
		return
	var review: Control = _checklist.winning_run_review() if _checklist != null else null
	# NO BODY TEXT. The panel is the "Completion" header, the rows that can be
	# ticked with it and their notes — the paragraph that used to explain the
	# resolve was read once and then scrolled past on every game after.
	ConfirmPanel.ask(self, "Completion", "", "Complete",
		func() -> void:
			if _checklist != null:
				_checklist.save_review_notes()
			report(true),
		func() -> void:
			# A No changes nothing — the boxes the review mirrored were written
			# straight through as they were clicked, so what the player left ticked
			# on this panel is what the checklist behind it is holding. Only the
			# unsaved note text is dropped, exactly as a No drops the note on any
			# other confirm.
			if _checklist != null:
				_checklist.drop_review_notes(),
		review, REVIEW_PANEL_W, true)

# asks: did you complete the real video game? It is the claim "✓ Completed Game"
# makes once its confirm is answered, and it drives the RECORD half of the report — the run's beaten set, the
# repeat-visit Dash, the lifetime tally, the Amulet win.
#
# It has nothing to do with the enemies. Clearing a goal is ticking that enemy's
# row (`fulfilled`), and beating the game clears nothing by itself — the two used
# to be one flag, back when the body standing there was the game's own and beating
# the game answered for it (GameLoop2.arrivals). So you can beat a game and leave
# everything on the board following you, or clear three old goals during a game
# you never finished, and the report says exactly that.
# `free_exit` waives the end-of-game spawn on this report and nothing else (see
# GameLoop2.beat_game's `road_spawns`). Only a teleport off a game in play sets it.
func report(beaten: bool, fulfilled: Variant = null, escaped: bool = false,
		free_exit: bool = false) -> void:
	if _phase != Phase.PLAYING or _chosen.is_empty():
		return
	# The board is about to play the whole resolve back — the front line striking,
	# the field closing in one column. Hold the screen on it: the run's state moves
	# on immediately (so nothing here waits on an animation), but the OFFERING
	# doesn't come back until the playback has finished. See _end_resolve.
	_resolving = true
	_after_report = true
	var played_game: GameData = _chosen.get("game")
	# A GOAL THE GAME BEING BEATEN SETTLES IS NOT SETTLED BY A GAME THAT WASN'T
	# (§7.7). Those rows arm and disarm freely all game — there is nothing to
	# resolve until the game is handed in — so a player can leave "Beat a game
	# without using magic" ticked and then report a loss or walk away, and without
	# this the claim would be honoured anyway.
	#
	# ONLY THE CHECKLIST'S OWN TICKS are filtered. A caller that passes an explicit
	# `fulfilled` list (a scroll's effect, DevTools, a test) is STATING that those
	# goals were met, and second-guessing that would make the argument mean
	# something different from what it says.
	var fulfilled_instances: Array = fulfilled if fulfilled is Array \
		else _honoured_fulfilments(beaten and not escaped)
	# AN ESCAPE OFF THE AMULET GAME IS AN ESCAPE (the test bot, 10 Dec 2026). The
	# run is won by CLEARING the Amulet game (docs/games-first-redesign.md: "Reach
	# and clear the Amulet game to win"), and an escape is walking away from a game
	# you could not beat, with no beat on the record. This read only "standing on
	# it", so three lost runs and the Escape button, or a Telepill taken mid-game,
	# won the run, and the record already disagreed: the Amulet win was never
	# written for an escape, but the run went down as won. Escaped, it is an
	# ordinary escape: the board follows you and the Amulet is still there to come
	# back to.
	var was_amulet: bool = bool(_chosen.get("amulet", false)) and not escaped
	# On Fracture 10 the Amulet game does not end the run: it starts the walk home
	# (docs/fracture-design.md §7). It is still a game beaten, recorded like any
	# other; the Amulet's own win waits for the start (GameStats.record_collapse_win).
	var collapsing: bool = was_amulet and GameLoop2.collapse_due()
	var amulet_win: bool = was_amulet and not collapsing
	# A PERFECTED visit (game ranks, §20.1): won with no lost run logged on THIS
	# visit. Read before beat_game, which closes the tracker out.
	var perfect_visit: bool = GameLoop2.attempts() == 0
	# Had the run been to this game before? Read BEFORE this visit is recorded, so
	# it is the SECOND trip to a game that pays the Dash (REPEAT_BEAT_DASH).
	#
	# PLAYED before, not beaten before. Walking back to a game you failed is the
	# same journey as walking back to one you cleared, and the Dash is paid for
	# making it; what has to be earned on the return trip is the goal (see the
	# grant below, which still wants this visit to be a real win).
	var repeat_beat: bool = played_game != null and GameState.has_played_game(played_game.id)
	# The event standing at this SPOT, read before _chosen is cleared. Keyed off
	# the graph slot rather than the game, because an event belongs to the place
	# (a dead end, §1) — a transmuted card plays a different game on the same node.
	var slot_here: StringName = StringName(_chosen.get("slot", &""))
	# THE LEVEL-UP IS TAKEN HERE, at the report, and nowhere else. It is a
	# winning-run row now (ReportChecklist's block of that name): the box arms and
	# disarms freely while the game is on, and this is the moment it means
	# something. `disabled` is still asked about, because a run saved mid-game by an
	# older build can carry a level-up that already resolved and locked
	# (ReportChecklist._lock_row) — paying that one again would pay it twice.
	var leveled: bool = _levelup_check != null and _levelup_check.button_pressed \
		and not _levelup_check.disabled
	# …and every masked character's row the same way (Mysterious Mask, §3.1).
	var masked_leveled: Array = []
	if _checklist != null:
		for mid in _checklist.mask_levelup_checks:
			var mcheck: CheckBox = _checklist.mask_levelup_checks[mid]
			if mcheck != null and is_instance_valid(mcheck) and mcheck.button_pressed \
					and not mcheck.disabled:
				masked_leveled.append(mid)
	# What the level-up paid, filled in below when one is actually taken and read
	# by `_post_snapshot` at the end of this function.
	var level_up_paid: Dictionary = {}
	# Snapshot where everyone stands BEFORE the resolve, so the animation can play
	# the strike and the advance back from the old positions to the new ones.
	var before: Dictionary = _board.capture_positions()
	# …and how much Health was standing before any of them swung, so the board can
	# take it down one strike at a time instead of showing the total up front.
	var hp_before: int = GameState.hp
	# …and the shields standing in front of that Health. Snapshotted rather than
	# derived: handing the game in expires every Temporary Shield whether or not
	# anything broke one, so what is left after the resolve says nothing about what
	# was there when the blows landed.
	var shields_before := Vector2i(GameState.shields, GameState.bonus_shields)
	# And what tier / board this game was fought on, so the step into the next one
	# can be announced rather than just silently happening (§7.3).
	var tier_before: int = _current_tier()
	var board_before := Vector2i(GameLoop2.grid_cols(), GameLoop2.grid_rows())
	_close_enemy_info()
	# The status half of the same self-report (§13): the player-buff goals ticked
	# and the enemy bonuses claimed. Read here, alongside the fulfilments, because
	# _end_resolve rebuilds the checklist and frees the boxes.
	var claims: Dictionary = _ticked_status_claims()
	# WHO is behind each ticked instance, read BEFORE the resolve. beat_game takes
	# a defeated body off the stack, so looking the instance up afterwards finds
	# nothing — which is exactly the enemies worth recording.
	var ticked_enemies: Dictionary = {}
	for inst in fulfilled_instances:
		for entry in GameLoop2.stack:
			if int(entry.get("instance", -1)) == int(inst):
				ticked_enemies[int(inst)] = entry.get("enemy")
				break
	# `clear_advertised` is false and always will be from here: the overworld's
	# checklist lists the bodies that walked on this game among all the others, so
	# they are already in `fulfilled_instances` if the player ticked them.
	_hold_loop_refresh = true
	var res: Dictionary = GameLoop2.beat_game(false, fulfilled_instances, claims,
		not free_exit, escaped, beaten)
	_release_loop_refresh()
	# THE FLOOR IS SWEPT ONTO THE HAUL SCREEN, not here: `_open_post_game` does it
	# as the screen opens, so the drops this report's own kills leave are on the
	# table with everything else (the owner, 12 Nov 2026).
	# …and the relic chest the evening earned, scaled by how much was killed and
	# how hard it was, paid only for a game you actually BEAT (§8.2). An escape is
	# not a win: the player walked away, and the bodies they cleared on the way out
	# keep their loot but buy no chest.
	#
	# THE ARITHMETIC IS READ FIRST, because claiming the chests is what empties it.
	# It is the faces that paid for the chest and what each was worth, and the haul
	# screen shows it above the chest instead of asserting a size at the player.
	var chest_sources: Array = GameLoop2.chest_point_breakdown()
	_queue_report_chests(beaten and not escaped)
	# What a status charged for a game it went unanswered (§13, Burn). GameLoop2 is
	# a model node and says nothing to the player, so the bite is announced here.
	_announce_status_penalties(res)
	# "After beating a game" is the dominant 2.0 item trigger (§8): fire it now so
	# owned items react (Burning Blood +1 Health, Meat on the Bone's conditional
	# heal), the Harvesting stat pays out, charged actives tick, and the toast
	# shows. Defeated-enemy drops were already banked by beat_game above.
	# Remember WHICH enemies fell at this game, so the Atlas can list them later
	# alongside whatever the player wrote about them.
	# Every defeat is banked twice: against the GAME it happened at (the Atlas's
	# "enemies beaten in <game>") and against the CHARACTER who did it (the
	# roster's trophy shelf). One call site, so the two can't disagree.
	# One loop, because there is one kind of defeat: whatever you cleared, it was
	# cleared AT this game. The body that walked on when you took it used to be
	# recorded separately, off the `goal_met` flag, and that is gone with the flag.
	# Read off the snapshot taken before the resolve, not off the stack — the ones
	# worth recording are precisely the ones no longer standing on it.
	if played_game != null:
		for inst in ticked_enemies:
			var cleared: GoalEnemyData = ticked_enemies[inst]
			if cleared != null:
				_record_defeat(played_game, cleared)
	# Everything a game gets CREDITED for. An escape is the one report that earns
	# none of it: the player walked away, so the "after beating a game" items don't
	# fire and nothing about the game is banked. The run itself still advances —
	# see games_played below — because the time was spent and the board closed in
	# regardless.
	# Was this game a play_game DETOUR (§10)? A detour is not an arrival: the run
	# was sent to a game off its route by an event it has already resolved, and the
	# far side of it is the stay-or-return question, not a fresh node's contents.
	var on_detour: bool = _play_return_to != &""
	# The event, rolled here and queued for once the board stops moving. An event
	# fires after EVERY game — including one the player escaped and one whose goal
	# they missed, because the time was spent either way and the event is what the
	# run does between hour-long roguelikes rather than a prize for winning.
	#
	# NEVER on a detour, though. A detour's destination is a game the run was
	# posted to by the last event; letting that game hand over an event of its own
	# chained one straight into the next and dropped it on top of the stay-or-
	# return question. (Punch Off's "I Can Take Them" is the case that showed it:
	# beat the mecha game, get asked whether to stay, and get a second event over
	# the top of the asking.)
	if played_game != null and not on_detour:
		_pending_event = EventSystem.roll_for_arrival(slot_here)
		_pending_event_node = slot_here
		# The deal chance (DealRooms): Batsaac's after a game no enemy took Health in,
		# never on the first — `games_played` has not moved for this one yet — and
		# anyone else's relic chance after the game a difficulty up lands in.
		_pending_deal = DealRooms.roll_after_game(_deal_rng, GameState.games_played)
		if _pending_deal:
			GameLog.add("A door opens…", DealRooms.DEVIL_COLOR)
	if played_game != null and not escaped:
		# The shop, if the player has opened one at this node (§19.10): the haul
		# screen's exit names it and its button is put back up behind the chain.
		# Read off the SLOT, not the game played there — the shelf is keyed by
		# node, so a transmuted node still sells from the same shelf.
		if ShopSystem.is_shop(slot_here):
			_pending_shop = slot_here
		# The item trigger fires on FINISHING a game, win or lose. Note that this
		# is deliberately a wider net than the beat below: it is what paces the
		# "after beating a game" items, and every one of them is balanced around
		# firing once per game played.
		# `shields_left` is what stood when the game ended (Knight Cap's gate).
		TriggerBus.game_beaten.emit({"game_id": played_game.id,
			"shields_left": int(res.get("shields_left", 0))})
		# …and the narrower moment: the game was actually WON (docs/loot-passives.md
		# §3). The report said it was beaten and it was not an escape — which this
		# block already guarantees — so a missed game pays the wider trigger above
		# and not this one.
		if beaten:
			TriggerBus.game_won.emit({"game_id": played_game.id})
			# …and narrower again: won with no lost run logged on this visit, the
			# game ranks' PERFECTED visit (Performance Based Health Insurance).
			if perfect_visit:
				TriggerBus.game_perfected.emit({"game_id": played_game.id})
		# NO GAME'S OWN LOOT any more (the owner, 18 Nov 2026: "lets get rid of the
		# extra loot from beating the game, it's not necessary"). A game pays its
		# chest and what the bodies cleared at it drop; `_queue_loot_drop` stays
		# for the tests that drive the queue directly.

	# WHERE THE RUN HAS BEEN. Every report is a game played, whatever it said: a
	# missed goal was still an evening spent on that game, and so was walking away
	# from it. This is what the offering's ⚡ badge and the returning Dash read
	# (has_played_game), and it is deliberately a wider net than the beat below.
	if played_game != null:
		GameState.note_game_played(played_game.id)
		# …and the same fact told to the clock. THE ONE PLACE A GAME'S SPLIT IS
		# BANKED, for the reason the line above is here: every finished game comes
		# through this funnel, so a beaten game, a missed goal and an escape all
		# stop the clock and all land in the split list with which of the three it
		# was written on them.
		RunTimer.finish_game(played_game.id, beaten, escaped)
		# THE ESCAPE STREAK: games walked out of in a row this run, which any other
		# hand-in breaks. Five earns the Abandon Hat (docs/customization.md §7).
		GameState.escape_streak = GameState.escape_streak + 1 if escaped else 0
		Cosmetics.note_escape_streak(GameState.escape_streak)

	# BEATEN MEANS WON. This block used to sit inside the one above — any report
	# that wasn't an escape banked the game, a missed goal included — so "⚔ Beaten
	# 11 times" counted visits, `has_beaten_game` meant "been here", and a game you
	# had failed counted as a win in the UI. Every one of those reads as a claim
	# about winning, so all of them require the goal to have actually been met.
	#
	# Recorded after the item trigger above, so a game_beaten item can't see a
	# half-updated tally.
	if played_game != null and not escaped and beaten:
		# The run's own record: what the Atlas's "beaten this run" and the free
		# escape (can_escape) read. Run-scoped and wiped by reset_run — beating
		# something in a previous run is not a fact about this one.
		GameState.note_game_beaten(played_game.id)
		# …and the reward for coming back: a game the run had already played,
		# beaten this time (§4). The trip is what earns it, the win is what
		# confirms it.
		if repeat_beat:
			_grant_repeat_dash(played_game, _dashed_here)
		# The lifetime tally the Collection, the tier list and the Atlas read
		# ("beaten N times"). An amulet clear records the win instead — it bumps
		# `beaten` too.
		if amulet_win:
			GameStats.record_amulet_win(played_game.id)
		else:
			GameStats.record_beaten(played_game.id)
		if perfect_visit:
			GameStats.record_perfect(played_game.id)
		# …and on the character's page: beaten playing as THIS character, which
		# is also what its rank counts (§20.9).
		GameStats.record_character_game(GameState.character_id, played_game.id,
			amulet_win, perfect_visit)
	elif played_game != null and not escaped and amulet_win:
		# The Amulet game finished WITHOUT its enemy's goal: still the run's win
		# (see the was_amulet branch below), so it is still the game the win goes
		# on the record against.
		GameStats.record_amulet_win(played_game.id)
		if perfect_visit:
			GameStats.record_perfect(played_game.id)
		GameStats.record_character_game(GameState.character_id, played_game.id,
			true, perfect_visit)
	# Level up (§3.1) — a fresh chance each game; skipped if the game just killed
	# the player.
	if leveled and not GameLoop2.run_over:
		# Into the run's ledger first, in the winning-run row's own wording — the
		# level-up used to bank this line as it resolved mid-game, and it resolves
		# here now (see ReportChecklist's winning-run block).
		var lvl_ch: CharacterData = Data.get_character2(GameState.character_id)
		if lvl_ch != null:
			GameLoop2.record_completed_goal("levelup",
				"%s, levelled up — %s" % [GameLoop2.BEATING_A_GAME,
					lvl_ch.level_up_condition])
		# What it paid, kept for the haul screen (see `_post_snapshot` below) so a
		# level-up's stat gains and its loot are reported alongside its chest
		# instead of landing silently.
		level_up_paid = _apply_level_up()
		# Which game the level was taken at, so the character's page can list it
		# beside whatever the player wrote about doing it here.
		if played_game != null:
			GameStats.record_level_up(played_game.id, GameState.character_id)
	# A MASKED LEVEL pays the masked character's stats and reward, not the hero's.
	# No bonus-level chain: Crown's extra roll is about the hero's own level.
	var mask_levels_paid: Array = []
	if not GameLoop2.run_over:
		for mid in masked_leveled:
			var mch: CharacterData = Data.get_character2(mid)
			if mch == null:
				continue
			GameLoop2.record_completed_goal("levelup",
				"%s, levelled up as %s — %s" % [GameLoop2.BEATING_A_GAME,
					mch.display_name, mch.level_up_condition])
			# On the GAME's record (its page, Roguelike Radio), but flagged as
			# borrowed so it never shows on the masked character's own page.
			if played_game != null:
				GameStats.record_level_up(played_game.id, mid, true)
			mask_levels_paid.append({"levels": 1, "character": mch.display_name,
				"condition": mch.level_up_condition, "reward": mch.level_up_reward,
				"stats": GameState.grant_level_up(_rng, mch)})
	# The event half of the same honour-system report (§5): claim the event goals
	# the player ticked. Read before games_played moves, because the tick below is
	# what ages them.
	_resolve_event_goal_rows()
	GameState.games_played += 1
	# The event goals age by one game. An expired one gets its "missed" line.
	for expired in GameState.tick_event_goals():
		var src: EventData2 = Data.get_event2(StringName(expired.get("event", &"")))
		if src != null and src.goal_missed != "":
			Notifications.notify(src.goal_missed, UITheme.DANGER)
			GameLog.add(src.goal_missed, UITheme.DANGER)
	# That count is what the difficulty tier is read off, so the board may have
	# just grown under the bodies standing on it (§7.3). Reconcile it and say so.
	if not GameLoop2.run_over:
		_announce_difficulty_step(tier_before, board_before)
	# HUNGER (docs/players-design.md §4): every game handed in costs 1, and one
	# handed in already starving costs Health. Last, after the game's loot was
	# queued, so food the haul is about to hand over cannot save you. ☠
	if not GameLoop2.run_over:
		HungerSystem.game_finished()
	_chosen = {}
	# Rating is a BUTTON, never a pop-up: remember the game so the "★ Rate <game>"
	# button on the select screen can score it whenever the player feels like it.
	if played_game != null:
		_last_played_game = played_game
	if GameLoop2.run_over:
		_phase = Phase.OVER
		_refresh()
		# Repaint first, then replay the strike + advance from the snapshot: the
		# board is already in its final state, the animation just shows how it got
		# there. The end-of-run screen waits for it to land (_end_resolve).
		_hold_for_resolve(_board.animate_resolve(before, res, hp_before, shields_before))
		return
	if collapsing:
		# THE COLLAPSE (docs/fracture-design.md §7): the Amulet is picked up and the
		# road walked fractures behind it. The run goes on from here exactly like
		# any report — the haul, then the offering — with the start as the goal,
		# and the screen showing the fracture comes up once the haul is left.
		_collapse_changes = GameLoop2.begin_collapse()
		was_amulet = false
	if was_amulet:
		# REACHING the Amulet game and playing it IS the run. It used to also
		# require the goal box — the goal-enemy standing there had to have its
		# condition met as well — so a player who got all the way to the Amulet
		# game and beat it, but hadn't happened to "destroy an enemy spawner"
		# while doing it, watched the run carry on as if nothing had happened.
		# The whole run is a search for one game; arriving and playing it is the
		# answer. The enemy's goal is a bonus on top, not the lock on the door.
		#
		# Winning ends the run through GameLoop2 (-> _on_run_won), and the last
		# advance still deserves to be seen before the win screen.
		GameLoop2.clear_amulet()
		_hold_for_resolve(_board.animate_resolve(before, res, hp_before, shields_before))
		return
	# WHAT THIS REPORT WAS, for the screen the game ends on (_open_post_game).
	# Recorded here, on the one path that survives the report — a run that ended
	# and a run that just won have their own screen and took the two `return`s
	# above — and read once the board has finished playing the resolve back.
	#
	# BEFORE THE REPAINT BELOW, not after it. This is also the flag that holds the
	# next offering back until the haul has been seen (_refresh_stage reads it), and
	# `_refresh` is three lines down: filled afterwards, the repaint had already
	# dealt the new table of cards and nothing repainted again to take it away, so
	# the offering flashed up under the haul screen exactly as before.
	_post_snapshot = {
		"game": played_game, "beaten": beaten, "escaped": escaped,
		"amulet": was_amulet, "res": res,
		"tier_before": tier_before, "board_before": board_before,
		# What bought the chest: {enemy, points} rows, read before the claim
		# emptied the pool. Empty on a report that earned no chest at all.
		"chest_sources": chest_sources,
		# …and what the LEVEL-UP paid, when one was taken: the condition, the
		# sheet's reward wording, and every stat line the chain granted. Empty on
		# a report with no level in it.
		"level_up": level_up_paid,
		"mask_level_ups": mask_levels_paid,
		# THE GAME'S RANK BAR, from where it stood when the game was picked to
		# where everything this game earned has put it (§20.4) — goals ticked
		# mid-game included, won or lost. Both ends equal when the start was not
		# recorded (a save from before ranks), so the bar shows without filling.
		"rank_from": _rank_from(played_game),
		# Beaten with no lost run: what the summary page marks PERFECT.
		"perfect": beaten and not escaped and perfect_visit,
		# Where this report's XP came from (ReportSummary): the parts now, less the
		# parts as they stood when the game was picked.
		"xp_sources": GameRanks.gained(GameLoop2.rank_start.get("parts", {}),
			GameRanks.xp_parts(played_game.id)) if played_game != null \
			and String(GameLoop2.rank_start.get("game", "")) == String(played_game.id) else [],
		"character_xp_sources": GameRanks.gained(GameLoop2.rank_start.get("character_parts", {}),
			GameRanks.character_xp_parts(GameState.character_id)) \
			if String(GameLoop2.rank_start.get("character", "")) == String(GameState.character_id) else [],
		"rank_to": GameRanks.xp(played_game.id) if played_game != null else 0,
		# …and THE CHARACTER'S (§20.9), the same way.
		"character_rank_from": _character_rank_from(),
		"character_rank_to": GameRanks.character_xp(GameState.character_id),
		"character_name": _character_display_name(),
		"character_id": String(GameState.character_id),
	}
	# The offering is BUILT here and shown later (_refresh_stage): a Scramble or a
	# Dash taken off the haul screen still has a table to act on, and the cards are
	# dealt off the run as it stands the moment it moved rather than off whatever
	# the haul screen's chain leaves behind.
	_phase = Phase.SELECT
	_build_choices()
	_refresh()
	# A play_game detour ends here (§10) — but it QUEUES rather than resolving on
	# the spot. Its payout and its stay-or-return question both belong on a screen
	# the player can see, and at this moment the board is still playing the resolve
	# back, so it waits behind that exactly as an event and a shop do (_end_resolve).
	# Marked BEFORE the save below, so a reload from it still owes the far side.
	if on_detour:
		_pending_detour = true
		_detour_beaten = not escaped
	# The run moved, so the recovery point moves with it.
	autosave()
	_hold_for_resolve(_board.animate_resolve(before, res, hp_before, shields_before))
	# THE HAUL WAITS FOR THE BOARD, and the board is the only thing it waits for.
	# The resolve is where the run's consequences are SHOWN — the front line
	# striking, the field closing a column — and a screen dropped over it turns the
	# one moment the board gets into a thing that happened behind a panel.
	#
	# It was opened here for one build, on the press, because the page had been
	# sitting on the overworld for the length of the playback with the game already
	# reported and nothing to do on it, and that read as a flash. The flash was the
	# OFFERING coming back into that window, not the animation filling it — the
	# offering is held until the haul is walked off now (_refresh_stage), so what
	# the playback plays over is the board and the checklist of the game just
	# handed in, which is what the animation is about.
	#
	# So the order is: the board plays, then the haul. `_end_resolve` opens it, and
	# a zero-length playback still gets there in the same frame (_hold_for_resolve
	# ends one synchronously), so a report with nothing to animate is as instant as
	# it ever was.

# The run just stepped up a difficulty tier, which widens the battlefield by a
# column and a row (§7.3). Reconcile the board's coordinates with its new size
# and announce BOTH halves of the step, because they pull in opposite directions
# and a player who only notices one will misread the other: the enemies get
# heavier, and the ground you have to lose before they reach you gets deeper.
#
# The new cells light up and pulse on the board itself (BattlefieldView's
# _rebuild_cells) — this is the words that go with them.
func _announce_difficulty_step(tier_before: int, board_before: Vector2i) -> void:
	var tier_now: int = RunDifficulty.current_tier()
	if tier_now == tier_before:
		return
	# Re-seat anything the old bounds had parked off-grid: a wider board is
	# somewhere for the overflow queue to finally stand.
	GameLoop2.sync_grid_bounds()
	var board_now := Vector2i(GameLoop2.grid_cols(), GameLoop2.grid_rows())
	var msg: String = "Difficulty up — %s." % RunDifficulty.tier_name(tier_now)
	if board_now != board_before:
		msg += " The battlefield grows to %d×%d." % [board_now.x, board_now.y]
	GameLog.add(msg, UITheme.GOLD)
	# THE CARD TOAST (the owner, 22 Nov 2026): the new tier, and the location it
	# dealt with its art. The chip on the strip glows until clicked, and that is
	# where the location is read — so the toast points there.
	var loc: LocationData = Locations.current()
	var title: String = "Difficulty up — %s" % RunDifficulty.tier_name(tier_now)
	if loc != null and GameLoop2.location_unseen:
		var line: String = "You enter %s. Click it on the strip to see what changed." \
			% loc.display_name
		if board_now != board_before:
			line = "You enter %s. The battlefield grows to %d×%d." \
				% [loc.display_name, board_now.x, board_now.y]
		Notifications.announce_card(title, line, UITheme.GOLD, loc.image)
	else:
		Notifications.announce_card(title, msg.trim_prefix(title + ".").strip_edges(),
			UITheme.GOLD)

# --- waiting out the board's playback --------------------------------------
#
# The resolve animation is the only place the run's consequences are ever SHOWN:
# what hit you, what closed in. The run's state moves on the instant the game is
# reported (nothing here waits on a tween) and so does the SCREEN — the next
# offering is already back on the left of the page while the board plays the
# strikes and the advance out on the right. The two halves are side by side, so
# neither has to wait for the other, and there is nothing to press in between.
#
# What IS still held back is the end-of-run screen: the blow that killed you is
# the last thing worth watching, and a verdict dropped on top of it wipes it off
# mid-flight. That's what `_resolving` marks now.

func _hold_for_resolve(seconds: float) -> void:
	if seconds <= 0.0 or not is_inside_tree():
		_end_resolve()
		return
	# process_always, so a resolve that opens a modal (a reward chest pausing the
	# tree) still finishes rather than stranding the screen mid-animation.
	get_tree().create_timer(seconds, true, false, true).timeout.connect(_end_resolve)

# The board has finished: hand the screen over to whatever the playback was
# standing in front of — today, only the end-of-run screen.
func _end_resolve() -> void:
	if not _resolving:
		return
	_resolving = false
	_refresh_stage()
	# The tracker's buttons go dead for the length of a playback (a second tick
	# mid-animation would be resolving a turn onto a board still sliding through
	# the last one), so the flag coming down has to repaint them. Without this a
	# lost run's own playback left "Lost a run" and "Undo" greyed until something
	# else happened to refresh the page.
	_refresh_attempts()
	# A pickup during the playback deferred its board repaint to here (see
	# _on_inventory_changed) — the board is the player's again now.
	if _board_dirty:
		_board_dirty = false
		_board.refresh()
	if _run_over_pending:
		_run_over_pending = false
		# A run that just ended has no room for either. The shop matters as much as
		# the event here: a shop can stand at the Amulet (§19.10), and winning the
		# run is not a cue to go shopping.
		_pending_event = null
		_pending_event_node = &""
		_pending_deal = false
		_pending_shop = &""
		_post_snapshot = {}
		_attempt_resolve = false
		_show_run_over()
		return
	# A LOST RUN'S TURN (§3) ends here rather than going down the chain a report
	# ends in: nothing was reported, so there is no haul, no event and no shop
	# waiting behind the playback. What there CAN be is a drop the turn shook loose
	# — a body a mine took off the board — held back while the board was moving.
	if _attempt_resolve:
		_attempt_resolve = false
		_open_next_drop.call_deferred()
		return
	_open_post_game()

# --- the screen a game ends on (PostCombatScreen) ---------------------------

# Hand the haul over to one screen: the relics that fell, the loot the game paid,
# the shop's shelf, the boss warning, and the numbers behind all of it.
#
# It opens HERE and nowhere earlier, which is the whole point. The drops are
# queued in the middle of `GameLoop2.beat_game` and used to be pumped straight
# onto the screen — on the next idle frame, with the board still playing the
# strike and the advance back behind them. The resolve animation is the only
# place the run's consequences are ever SHOWN, and it was being asked to share
# the screen with "do you want this relic".
#
# Nothing else that reaches _end_resolve has a report behind it, and those carry
# straight on down the chain they always did.
func _open_post_game() -> void:
	if _post_screen != null and is_instance_valid(_post_screen):
		# NOTHING NEW TO SHOW, so the screen already standing keeps the page: the
		# chain behind it is `_on_post_game_finished`'s to run, once, and falling
		# into the branch below would fire the event over the top of a haul the
		# player is still reading.
		if _post_snapshot.is_empty():
			return
		# A NEW REPORT WITH A HAUL STILL STANDING. A run cannot do this — the screen
		# is modal and has to be left before another game can be played — but a
		# caller that manages it must not have the new haul silently swallowed by
		# the old one, which is what a bare `return` here did. `abandon` rather than
		# `dismiss`: the way out of the old screen would run a chain that belongs to
		# a game two reports ago.
		_post_screen.abandon()
		_post_screen = null
	if _post_snapshot.is_empty():
		RankRewardQueue.release()
		_open_pending_event()
		return
	# HELD, NOT CLEARED YET. Between this and the screen actually standing up, the
	# two of them are what keeps the next offering off the page (_refresh_stage) —
	# dropping it here would leave a window in which neither is set, and anything
	# below that repaints (a route map finishing, a chest handed over) would deal
	# the cards into it. It is cleared once `_post_screen` has taken over the job.
	var snap: Dictionary = _post_snapshot
	# The queue is the screen's now. It stays a queue on the page's side (an
	# out-of-band offer still opens its own modal, see _pump_drops) — this is only
	# what THIS report put in it.
	var drops: Array = _drop_queue.duplicate()
	_drop_queue.clear()
	# THE FLOOR GOES ON THE TABLE (the owner, 12 Nov 2026: "make sure loot on the
	# ground shows up on the table at the rewards screen… and if the player doesn't
	# take it there, it goes away"). Everything lying on the board when the game is
	# reported — a kill's drop nobody picked up, a piece the player put down — is
	# swept here and offered with the game's own payout. It is the last offer:
	# what is left on the table when the screen is done is gone, the way any payout
	# left there is. Between 28 Oct and now the floor outlived the report and was
	# reached through the screen's ⚔ Combat button, which most pieces never were.
	for held in GameLoop2.sweep_drops():
		var piece: Dictionary = _drops.floor_loot(held)
		if not piece.is_empty():
			drops.append({"loot": [piece]})
	# THE BOSS WARNING, taken over from _maybe_announce_boss rather than left to
	# open behind this screen. A boss round is announced between two games, and
	# this screen is what stands between them; marking the round announced here is
	# what stops the popup arriving afterwards to say it again.
	var boss_tier: String = ""
	var bosses: Array = []
	if _boss_due_next() and not GameLoop2.run_over \
			and _boss_notice_for != GameState.spawn_events:
		_boss_notice_for = GameState.spawn_events
		boss_tier = _boss_notice_tier()
		for choice in _choices:
			if bool(choice.get("boss", false)) and choice.get("enemy") != null:
				bosses.append(choice.get("enemy"))
	# THE SHELF IS NOT CLAIMED, only NAMED. The haul screen used to borrow it —
	# mount it in its own column and hand it back on the way out — and it doesn't
	# any more (PostCombatScreen.shop_id): the id goes over purely so its exit
	# button can say "Go to Shop", and `_pending_shop` stays set so the chain
	# behind the screen mounts the shelf under the board exactly as it does when no
	# haul screen was involved.
	#
	# Tested on the same terms _open_pending_shop mounts one — only where the
	# player is actually STANDING — so the button never promises a shop that method
	# is about to turn down.
	var shop_id: StringName = _pending_shop
	if shop_id == &"" or GameLoop2.run_over or shop_id != GameState.current_game_id:
		shop_id = &""
	# The map goes before the haul arrives. It is routed from where the run stood
	# when it was opened, the run has just moved, and — since it is raised on a
	# layer above this screen — it would otherwise sit on top of the haul with the
	# chests and the payout hidden behind it.
	_dismiss_route_map()
	_dismiss_offer_path()
	# …and so does the XP card. Its climb is the summary's first page, drawn there
	# in full; left up, the corner card sat over the summary's own buttons (the
	# test bot's look at the screen, 10 Dec 2026: "Rank-up reward" half hidden).
	if _xp_popup != null and is_instance_valid(_xp_popup):
		_xp_popup.retreat()
	_post_screen = PostCombatScreen.open(self, snap, drops,
		_pending_event != null or _pending_deal, shop_id, boss_tier, bosses)
	# The screen is up, so it is the one holding the offering back now (see above).
	_post_snapshot = {}
	var screen: PostCombatScreen = _post_screen
	_post_screen.finished.connect(func(): _on_post_game_finished(screen))
	# EVERYTHING THE GAME EARNED, ON THE ONE SCREEN. Chests banked while the game
	# was still on were held rather than thrown over the checklist one at a time
	# (see _redeem_pending_chests) — a goal ticked mid-game, a level-up taken, a
	# status objective answered. This is the screen they were waiting for, so they
	# go on it beside the kill chest and the loot the drop paid.
	_hand_chests_to_post_game()

# The player is done with the haul: carry on down the chain the report always
# ended in — the event, then the shop, then the boss notice, then the detour
# question. The shelf needs no handover any more; the screen never borrowed it, so
# `_pending_shop` is still set and `_open_pending_shop` mounts it in its turn.
func _on_post_game_finished(haul: PostCombatScreen) -> void:
	_post_screen = null
	# Its exit named the shop, so the shop is where it leads (_open_pending_shop).
	_shop_from_haul = haul != null and is_instance_valid(haul) and haul.shop_id() != &""
	_refresh()
	autosave()
	# THE COLLAPSE'S SCREEN comes first when the game just handed in was the
	# Amulet on Fracture 10, and the chain carries on behind it.
	if not _collapse_changes.is_empty():
		var changes: Array = _collapse_changes
		_collapse_changes = []
		var screen := CollapseScreen.open(self, changes, _walked_road(), home_path())
		screen.finished.connect(_open_pending_event)
		return
	_open_pending_event()
	# A Mysterious Mask taken off the haul waited for it to close (§3.1), and so
	# did any chests past the haul's batch (CHEST_BATCH).
	if GameState.pending_masks > 0 or GameState.pending_chests > 0:
		call_deferred("_redeem_pending_chests")

# `_adopt_shop` lived here: it took the shelf the haul screen had borrowed and
# reparented it under the board. Nothing borrows the shelf now — the screen knows
# only the shop's node id, so its exit button can name it — and `_set_shop_here` puts the
# shop's button up in its own turn down the chain, which is what it always did on every path
# that did not go through a haul screen.

# Pull the screen off the wall for a reset. `abandon` rather than `dismiss`: the
# player is not leaving the haul, the run is ending under it, and firing the way
# out here would resume a dead run's event chain in the middle of start_run.
func _dismiss_post_game() -> void:
	if _post_screen != null and is_instance_valid(_post_screen):
		_post_screen.abandon()
	_post_screen = null
	_post_snapshot = {}

# Open the queued event, if any. The offering behind it is already rebuilt, so
# the modal lands on the screen the player is about to act on rather than on a
# board mid-resolve.
#
# A game with a shop pays its event like any other since §19.10, so a node can
# owe both, and the shop opens behind the event here. The shop comes second
# because an event is a decision with consequences and a shop is spending, so the
# money should be spent knowing how the event went.
func _open_pending_event() -> void:
	# BATSAAC'S BONUS DOOR FIRST (DealRooms), with the game's own event left queued
	# behind it: `_on_event_finished` comes back here for that one. No node is spent
	# by it — the game still pays its ordinary event.
	if _pending_deal:
		_pending_deal = false
		var door: EventData2 = DealRooms.open_door(_deal_rng)
		if door != null:
			_raise_event(door, &"")
			return
	var ev: EventData2 = _pending_event
	var node: StringName = _pending_event_node
	_pending_event = null
	_pending_event_node = &""
	if ev == null:
		_open_pending_shop()
		return
	# A DEVIL ROOM DRAWN FROM THE BAG is only a door until it opens: whether it is a
	# Devil's or an Angel's is decided now, by Repentance's coin flips.
	if DealRooms.is_deal_event(ev):
		var door: EventData2 = DealRooms.open_door(_deal_rng)
		if door != null:
			ev = door
	_raise_event(ev, node)

# Put `ev` on the screen, spending `node`'s event if it names one.
func _raise_event(ev: EventData2, node: StringName) -> void:
	_event_modal = load(EVENT_MODAL2_SCRIPT).open(self, ev, node)
	_event_modal.finished.connect(_on_event_finished)

# Raise `ev` here and now, outside the beat-a-game path that normally queues one.
# The dev panel's event starter is the caller: authoring an event means wanting to
# look at it, and waiting for placement to hash it onto a leaf you can reach is
# not a workflow. It goes through _open_pending_event rather than calling
# EventModal2 itself, so a started event is wired up exactly as a real one — the
# same finished handler, the same refresh and autosave, and `play_game` actually
# posting the run off to a tagged game.
#
# Returns false when the screen is not in a state to hold one.
func open_event(ev: EventData2) -> bool:
	# `_pending_event` already holding one means a real event is queued behind a
	# resolve that is still playing; overwriting it would silently eat the event
	# the run actually earned.
	if ev == null or GameLoop2.run_over or _event_modal != null or _pending_event != null:
		return false
	_pending_event = ev
	_open_pending_event()
	return _event_modal != null

func _on_event_finished(play_request: Dictionary) -> void:
	_event_modal = null
	# Machines an event put in front of you belong to that event, and the modal
	# has already taken them away (EventModal2._end_objects) — precisely the ones
	# it spawned, where this used to clear the board outright and take a machine
	# that was standing at the game before the event with it.
	#
	# AND THE PANEL COMES BACK FOR ANYTHING THAT SURVIVED. The modal's own clearing
	# emits `objects_changed` while it is still open, and `_sync_object_panel`
	# answers that by taking the under-board panel DOWN — correctly, since an event
	# owns the screen while it is up. Nothing emits again afterwards, so a machine
	# that was standing at the game before the event (a card's Blood Donation
	# Machine, say) would have kept living in ObjectSystem with no panel to press it
	# on. Asked once here, now that the modal is gone.
	_sync_object_panel()
	_refresh()
	autosave()
	if not play_request.is_empty():
		# The event is sending the player off to another game. The shop stays owed
		# and opens when that detour comes back through _end_resolve, rather than
		# being dropped over the top of a game about to start.
		_start_play_game(play_request)
		return
	# A bonus deal room was in front of the game's own event: that one now.
	if _pending_event != null and not GameLoop2.run_over:
		_open_pending_event()
		return
	_open_pending_shop()

# Open for business the shop owed at this node, if any (§14, §19.1): the 🛒 Shop
# button goes up by the offering and stays for the whole visit. Nothing is blocked
# by it and nothing waits on it, so the chain carries straight on to the boss
# notice — unless the haul screen's "Go to Shop" was what got here, in which case
# the shop opens, because that is the button the player pressed.
func _open_pending_shop() -> void:
	var gid: StringName = _pending_shop
	_pending_shop = &""
	var from_haul: bool = _shop_from_haul
	_shop_from_haul = false
	# The end of the chain a report opened: the next game is the question now.
	if _after_report:
		_after_report = false
		_render_choices()
	# Only where the player is actually STANDING. As a modal a shop could be raised
	# anywhere; as a place on the page it cannot, and the one path that gets here
	# from somewhere else is a node that owed both an event and a shop, where the
	# event posted the run off to another game (§10). A shop mounted under the
	# board while the run stands two games away from it would be a worse answer
	# than no shop. The shelf is keyed by NODE, so "standing on it" is simply the
	# node the run is on.
	if gid != &"" and not GameLoop2.run_over and gid == GameState.current_game_id:
		_set_shop_here(gid)
		_shop_entered_here = false
		if from_haul:
			open_shop()
	_maybe_announce_boss()

# --- screens the page opens, compiled when they are OPENED ------------------
#
# Loading this script used to compile 49 others first, because a class named
# anywhere in it — a `var x: Collection`, a `SettingsModal.open(...)`, a
# `preload(...)` — is compiled before the page can be. That was ~1.4 s between
# pressing Start Run and the page appearing (docs/performance-backlog.md §6),
# and most of it paid for screens a run may never open: the Collection, the
# Settings, the manual, the tier list, the run-over and history screens, the
# event and reward modals, the map window.
#
# So those are reached by PATH — `load(X_SCRIPT)` at the moment they open — and
# the vars that hold them are untyped. A `load()` is lazy even with a literal
# path (measured: 39 scripts compiled either way), so it is `preload` and a
# class name that make a dependency eager, and it is those that must not come
# back here for a screen the page only opens on demand.
#
# The cost moves to the first time each screen opens, once a session.
# The one piece of the run-history screen the page draws itself: the arrows on
# the road strip. Its own file, so preloading it costs one small script rather
# than the history screen and the star chart behind it.
const ROUTE_ARROW := preload("res://scripts/ui/RouteArrow.gd")
const BOSS_NOTICE_MODAL_SCRIPT := "res://scripts/redesign2/BossNoticeModal.gd"
const COMPLETED_GOALS_PANEL_SCRIPT := "res://scripts/redesign2/CompletedGoalsPanel.gd"
const EVENT_MODAL2_SCRIPT := "res://scripts/redesign2/EventModal2.gd"
const SHOP_MODAL_SCRIPT := "res://scripts/redesign2/ShopModal2.gd"
const GRAVEYARD_PANEL_SCRIPT := "res://scripts/redesign2/GraveyardPanel.gd"
const FULL_INVENTORY_SCRIPT := "res://scripts/redesign2/FullInventory.gd"
const CAMP_SCRIPT := "res://scripts/runtime/Camp.gd"
const CAMP_SCREEN_SCRIPT := "res://scripts/redesign2/CampScreen.gd"
const LOOT_USE_MODAL_SCRIPT := "res://scripts/redesign2/LootUseModal.gd"
const RUN_LOG_SCREEN_SCRIPT := "res://scripts/redesign2/RunLogScreen.gd"
const RUN_MAP_MODAL_SCRIPT := "res://scripts/redesign2/RunMapModal.gd"
const RUN_OVER_SCREEN_SCRIPT := "res://scripts/redesign2/RunOverScreen.gd"
const MAP_VIEW_SCRIPT := "res://scripts/ui/MapView.gd"
const COLLECTION_SCRIPT := "res://scripts/ui/Collection.gd"
const RATE_GAME_MODAL_SCRIPT := "res://scripts/ui/RateGameModal.gd"
const REWARD_SCREEN_SCRIPT := "res://scripts/ui/RewardScreen.gd"
const SETTINGS_MODAL_SCRIPT := "res://scripts/ui/SettingsModal.gd"
const RADIO_SCREEN_SCRIPT := "res://scripts/ui/RadioScreen.gd"
const TIER_LIST_SCREEN_SCRIPT := "res://scripts/ui/TierListScreen.gd"

# --- the checklist's ceiling ----------------------------------------------
#
# The checklist is the one thing on the page with no upper bound: a row per body
# standing, and §19.5 stands more of them every time a game is lost with nothing
# down. So it gets whatever height the LEFT COLUMN has left under the window and
# scrolls inside that, rather than pushing the page past it.
#
# The budget is read off the live page, not off a constant: the room is the page
# scroll's height, less every row of the page outside the two columns, less
# everything in the left column that is not the checklist. A taller window (the
# canvas is 1280x720 at least, and "expand" can hand back more) is a taller
# checklist, and a left column that grows for any other reason — an offering name
# wrapping, the attempt strip — is paid for out of the checklist rather than out
# of the window.
#
# Only ever the left column's business. The page is the taller of the two
# columns, and when the RIGHT one binds, squeezing the checklist would buy
# nothing, so the budget is measured against the window and not against the
# board beside it.
func _queue_fit_checklist() -> void:
	if _fit_checklist_queued:
		return
	_fit_checklist_queued = true
	_fit_checklist.call_deferred()

#
# AND IT SHRINKS TO FIT BEFORE IT SCROLLS (the owner, 11 Nov 2026: "make sure no
# scrolling required on the combat screen"). A list longer than its room is drawn
# first laid out in TWO COLUMNS (ChecklistFlow) — most rows are a short sentence
# that was leaving half the panel empty — and, if that is still too tall, drawn
# SMALLER: the whole box scaled down, and laid out that much WIDER so the scaled
# rows still span the panel (and a goal that wrapped at full size usually stops
# wrapping, which is height back for free). Everything stays on screen at once:
# the rows, their tick boxes, the portraits that pair them with the board. The
# scrollbar is still there underneath as the last resort, past CHECKLIST_MIN_SCALE
# — some sixteen goals on a 720p window — where smaller would stop being legible.
# THE FLOOR WAS 0.5 and the owner raised it (15 Nov 2026: "raise it so it stays
# readable and scrolls on very crowded boards"): 13px text drawn at half size was
# a 6px smear, and a scrollbar on a very crowded board is the better trade.
#
# The scale only ever SHRINKS while the same rows are up, with a few guarded
# steps back up, because the height it is fitting depends on the width it sets
# (wider rows wrap less): free to move both ways it can chase its own tail. A
# different list (the row count, or the room) starts again from full size.
const CHECKLIST_MIN_SCALE := 0.75
const CHECKLIST_REGROW_STEPS := 2
# The fewest rows worth splitting: under this a second column is two stubs.
const CHECKLIST_SPLIT_ROWS := 5
var _verify_fit: Control = null         # the scaled box's frame inside the scroll
var _checklist_scale: float = 1.0
var _checklist_fit_sig: String = ""
var _checklist_regrow: int = 0
var _checklist_unsplit_tries: int = 0
# A JUMP IN HEIGHT IS NOT BELIEVED ON SIGHT (the owner, 15 Nov 2026: "i clicked
# the + on the bony and the checklist kept shrinking way too small"). A + repaints
# the rows, and the first measure after a repaint catches them before they have
# their width — every goal wrapping a word a line, four times its real height.
# Shrinking to that sent the list to the floor in one press, and the two regrow
# steps were spent by the next press. So a list suddenly much taller than the
# last one measured waits a frame and is measured again; still tall, it is real.
var _checklist_last_content: float = 0.0
var _checklist_waited: bool = false

func checklist_scale() -> float:
	return _checklist_scale

func _fit_checklist() -> void:
	_fit_checklist_queued = false
	if _verify_scroll == null or not is_instance_valid(_verify_scroll) \
			or _scroll == null or _left_col == null:
		return
	var room: float = _scroll.size.y
	# ONLY WHILE A GAME IS IN PLAY. Between games the same box holds the standing
	# Goals list under the offering, in what little the cards leave it; split and
	# shrunk there it was a cramped footnote, so it keeps its scroll (12 Nov 2026).
	var fitting: bool = _phase == Phase.PLAYING
	var sig: String = "%d|%d|%d" % [_verify_box.get_child_count(), int(room), int(fitting)]
	if sig != _checklist_fit_sig:
		_checklist_fit_sig = sig
		_checklist_scale = 1.0
		_checklist_regrow = CHECKLIST_REGROW_STEPS
		_verify_box.columns = 1
		_checklist_unsplit_tries = 1
		_lay_checklist()
	var s: float = _checklist_scale
	var content: float = _verify_box.get_combined_minimum_size().y
	if fitting and not _checklist_waited and _checklist_last_content > 0.0 \
			and content > _checklist_last_content * 1.5 and is_inside_tree():
		_checklist_waited = true
		if not get_tree().process_frame.is_connected(_queue_fit_checklist):
			get_tree().process_frame.connect(_queue_fit_checklist, CONNECT_ONE_SHOT)
		return
	_checklist_waited = false
	_checklist_last_content = content
	var shown: float = content * s
	var want: float = shown
	if room > 0.0 and _scroll.get_child_count() > 0:
		var page: Control = _scroll.get_child(0)
		var main_row: Control = _left_col.get_parent()
		# What the page spends outside the two columns (the banner, the gaps).
		var outside: float = page.get_combined_minimum_size().y \
			- main_row.get_combined_minimum_size().y
		# What the left column spends that is not the checklist.
		var beside: float = _left_col.get_combined_minimum_size().y \
			- _verify_scroll.custom_minimum_size.y
		var budget: float = room - outside - beside
		if not fitting:
			pass
		elif _verify_box.columns > 1 and is_equal_approx(s, 1.0) \
				and _checklist_unsplit_tries > 0 and shown * 1.7 <= budget:
			# A SPLIT MADE TOO EARLY IS TAKEN BACK, ONCE. The first fit can run
			# while the page is still settling (the offering not yet put away, the
			# rows not yet at their width), measure a list far taller than it is,
			# and split one that fits. With this much room over, the plain list is
			# tried again; if it really does not fit it splits again and stays.
			_checklist_unsplit_tries -= 1
			_verify_box.columns = 1
			_queue_fit_checklist.call_deferred()
		elif budget > 0.0 and shown > budget + 0.5 and _verify_box.columns == 1 \
				and _verify_box.get_child_count() >= CHECKLIST_SPLIT_ROWS:
			# A second column first; the next pass measures it and scales if it
			# is still too tall.
			_verify_box.columns = 2
			_queue_fit_checklist.call_deferred()
		elif budget > 0.0 and shown > budget + 0.5 and s > CHECKLIST_MIN_SCALE:
			# A pixel under, so rounding never leaves a one-pixel scrollbar.
			s = maxf(CHECKLIST_MIN_SCALE, s * (budget - 1.0) / shown)
		elif budget > 0.0 and s < 1.0 and shown < budget * 0.9 and _checklist_regrow > 0:
			_checklist_regrow -= 1
			s = minf(1.0, s * budget / shown * 0.97)
		if not is_equal_approx(s, _checklist_scale):
			_checklist_scale = s
			shown = content * s
		want = clampf(budget, minf(shown, CHECKLIST_FLOOR), shown)
	_lay_checklist()
	want = floorf(maxf(want, 0.0))
	if absf(want - _verify_scroll.custom_minimum_size.y) >= 1.0:
		_verify_scroll.custom_minimum_size.y = want

# Stand the box in its frame at the current scale: `1 / scale` times the frame's
# width, so that scaled it spans the frame exactly. The frame is a plain Control
# (a container would undo the scale), so the box's size is set by hand, and its
# own minimum height changing — a goal re-wrapping at the new width — comes back
# round through `_queue_fit_checklist`.
func _lay_checklist() -> void:
	if _verify_fit == null or not is_instance_valid(_verify_fit):
		return
	var s: float = _checklist_scale
	var h: float = _verify_box.get_combined_minimum_size().y
	_verify_box.scale = Vector2(s, s)
	_verify_box.position = Vector2.ZERO
	_verify_box.size = Vector2(_verify_fit.size.x / s, h)
	var tall: float = floorf(h * s)
	if absf(tall - _verify_fit.custom_minimum_size.y) >= 1.0:
		_verify_fit.custom_minimum_size.y = tall

# --- the shop (§14.4) -------------------------------------------------------

# The run stands in `gid`'s shop: put the 🛒 Shop button up. Replaces whatever
# shop was there — you can only be standing in one.
func _set_shop_here(gid: StringName) -> void:
	_clear_shop()
	if not ShopSystem.is_shop(gid):
		return
	_shop_here = gid
	_paint_shop_button()

# Arriving at a game the player has opened a shop at puts its button straight up
# (§19.10): the shop is there for the whole visit, before the game as well as after.
func _arrive_at_shop() -> void:
	_set_shop_here(GameState.current_game_id)
	_shop_entered_here = false

# A SHOP IS WALKED INTO BETWEEN GAMES, NEVER DURING ONE (the owner, 11 Nov 2026:
# "go to shop only when outside of combat, and have that show up there"). While a
# game is in play the bar is a meter and the 🛒 button is put away with the
# offering it stands on; both come back the moment the game is reported. The haul
# screen's "Go to Shop" lands here too, by which time the run is back on SELECT.
func can_shop_now() -> bool:
	return _phase == Phase.SELECT and not GameLoop2.run_over \
		and GameState.current_game_id != &""

# THE SHOP BAR, PRESSED (§19.10). Standing at a game with a shop opens it; standing
# at one without, with the bar full, opens a new shop here and then walks in.
# Returns the pop-up, or null when there was nothing to open — which, since 11 Nov
# 2026, includes any press while a game is in play (`can_shop_now`).
func press_shop_bar():
	var here: StringName = GameState.current_game_id
	if not can_shop_now():
		return null
	if not ShopSystem.is_shop(here):
		if not ShopSystem.open_at(here):
			return null
		var game: GameData = Data.get_game(here)
		GameLog.add("🛒 A shop opens at %s — it stays here for the rest of the run." % (
			game.display_name if game != null else String(here)), UITheme.SHOP_GREEN)
		_set_shop_here(here)
		_shop_entered_here = false
	elif _shop_here != here:
		_set_shop_here(here)
	return open_shop()

# Open the shop the run is standing in, as a pop-up. Returns the pop-up, or null
# when there is no shop here (or one is already open, which is returned instead).
func open_shop():
	if _shop_modal != null and is_instance_valid(_shop_modal):
		return _shop_modal
	if _shop_here == &"" or not can_shop_now():
		return null
	_shop_modal = load(SHOP_MODAL_SCRIPT).open(self, _shop_here)
	if _shop_modal == null:
		return null
	# The room's machines are drawn in it; the copy under the board steps aside.
	_sync_object_panel()
	# Walking into the shop is the moment (Chaos the Clown): once an arrival, the
	# first time the door is opened, rather than every time.
	if not _shop_entered_here:
		_shop_entered_here = true
		TriggerBus.shop_entered.emit({"game_id": _shop_here})
	var modal = _shop_modal
	modal.finished.connect(func():
		if _shop_modal == modal:
			_shop_modal = null
		_sync_object_panel()
		_refresh()
		autosave())
	return _shop_modal

# The button: up while a shop is open for business here, in the shop's green so it
# reads as the thing to press. Always "Shop", never the keeper's name: a name is a
# width, and the left column's width is the 720p page's fit (the pop-up names the
# keeper the moment it opens).
#
# IT IS ALSO HOW A NEW SHOP IS OPENED (11 Nov 2026). The bar moved to the board's
# DIFFICULTY strip and became a meter, so a full bar puts this same button up as
# "🛒 Open Shop" at a game with none. Either way it stands on the offering's
# heading, which is only on screen between games — the one time a shop may be
# walked into (`can_shop_now`).
func _paint_shop_button() -> void:
	_paint_shop_bar()

# The button's own face. Painted from `_paint_shop_bar`, because everything that
# moves the bar (a kill, an arrival, a report) can change what this says.
func _paint_shop_btn_face() -> void:
	if _shop_btn == null or not is_instance_valid(_shop_btn):
		return
	var here: StringName = GameState.current_game_id
	var can_open: bool = _shop_here == &"" and here != &"" and not GameLoop2.run_over \
		and ShopSystem.can_open_at(here)
	_shop_btn.visible = _shop_here != &"" or can_open
	_shop_btn.text = "🛒  Open Shop" if can_open else "🛒  Shop"
	if can_open:
		_shop_btn.tooltip_text = "The shop bar is full. Open a shop here for the rest of the run."
	elif _shop_here != &"" and ShopSystem.has_seen(_shop_here):
		_shop_btn.tooltip_text = ShopSystem.headline(_shop_here)
	else:
		_shop_btn.tooltip_text = "There is a shop at this game. Walk in."

func _build_shop_button() -> Button:
	var btn := HoverButton.new()
	btn.name = "ShopButton"
	btn.text = "🛒  Shop"
	btn.visible = false
	btn.add_theme_font_size_override("font_size", UITheme.FONT_HEAD)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var green: Color = UITheme.SHOP_GREEN
	btn.add_theme_stylebox_override("normal", UITheme.flat(green.lerp(UITheme.BG, 0.62), 8, 10, 2, green))
	btn.add_theme_stylebox_override("hover", UITheme.flat(green.lerp(UITheme.BG, 0.42), 8, 10, 2, green.lerp(Color.WHITE, 0.3)))
	btn.add_theme_stylebox_override("pressed", UITheme.flat(green.lerp(UITheme.BG, 0.30), 8, 10, 2, green))
	btn.add_theme_stylebox_override("focus", UITheme.flat(Color(0, 0, 0, 0), 8, 0, 0))
	btn.add_theme_color_override("font_color", green.lerp(Color.WHITE, 0.55))
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(func(): press_shop_bar())
	return btn

# Everything mounted under the board because the run is STANDING HERE: the node's
# shop and any machines. Both have the same lifetime — travelling on ends them —
# and they differ in what survives it. A shop's shelf lives on in ShopSystem, so
# coming back to a game with a shop is a real option; a machine is simply gone, and the next
# one you meet is a different machine with its own press counts.
func _leave_node() -> void:
	_clear_shop()
	_clear_objects()
	ObjectSystem.clear()


# --- the machines on the page (docs/object-sheet-authoring.md) -------------

# Bring the under-board panel into line with what ObjectSystem is holding: mount
# it when machines appear, take it down when the last one goes. Driven off the
# signal rather than called at the spawn sites, so a machine spawned from the dev
# panel, from an item, or from anything added later lands on the page without
# that caller knowing the panel exists.
func _sync_object_panel() -> void:
	if not ObjectSystem.has_live() or GameLoop2.run_over:
		_clear_objects()
		return
	# An event showing its own machines owns them for as long as it is open; a
	# second copy under the board would be the same buttons twice.
	if (_event_modal != null and is_instance_valid(_event_modal)) \
			or (_shop_modal != null and is_instance_valid(_shop_modal)):
		_clear_objects()
		return
	if _object_panel != null and is_instance_valid(_object_panel):
		return
	if _right_col == null:
		return
	_object_panel = ObjectPanel2.mount(_right_col)
	if _object_panel != null:
		# Only if it is still THE panel: one that outlived its last machine to show
		# it break (ObjectPanel2.close) can finish after a new one has been mounted.
		var mounted = _object_panel
		_object_panel.finished.connect(func():
			if _object_panel == mounted:
				_object_panel = null
			_sync_board_budget())
	_sync_board_budget()


func _clear_objects() -> void:
	if _object_panel != null and is_instance_valid(_object_panel):
		_object_panel.close()
	_object_panel = null
	_sync_board_budget()


# The board pays for whatever is mounted under it. The right column is 626px of
# a 688px page — the overworld is built to fit a 720p canvas with about five
# pixels to spare — so a shop or a rank of machines below the board has nowhere
# to come from but the board itself. It shrinks its cells while it is sharing the
# column and springs back when it stops, which is when you travel on.
func _sync_board_budget() -> void:
	var shared: bool = _object_panel != null and is_instance_valid(_object_panel)
	if BattlefieldView.set_sharing_column(shared) and _board != null:
		_board.refit()

# THE BOARD FITS THE ROOM THE PAGE HAS (the owner, 26 Nov 2026: a scroll bar down
# the page). The right column is the board, and its budgets were sized for a
# 720-tall canvas with the header at its usual height — with 2 px to spare, so a
# header a few px taller put the page over. The column's overflow is measured and
# the grid is capped by exactly that much (BattlefieldView.set_height_cap), plus
# BOARD_SLACK so a pixel of rounding never brings the bar back. The cap is lifted
# and measured again whenever the room, the grid or the column sharing changes,
# so a window or a header with room to spare gets the full-size board.
const BOARD_SLACK := 4.0
var _board_fit_queued: bool = false
var _board_fit_sig: String = ""

func _queue_fit_board() -> void:
	if _board_fit_queued:
		return
	_board_fit_queued = true
	_fit_board_to_room.call_deferred()

func _fit_board_to_room() -> void:
	_board_fit_queued = false
	if _board == null or not is_instance_valid(_board) or _scroll == null \
			or _right_col == null or _scroll.get_child_count() == 0:
		return
	var room: float = _scroll.size.y
	if room <= 0.0:
		return
	var sig: String = "%d|%d|%d|%d" % [int(room), GameLoop2.grid_cols(), GameLoop2.grid_rows(),
		int(BattlefieldView.is_sharing_column())]
	if sig != _board_fit_sig:
		_board_fit_sig = sig
		if BattlefieldView.set_height_cap(-1):
			_board.refit()
	var page: Control = _scroll.get_child(0)
	var main_row: Control = _right_col.get_parent()
	var outside: float = page.get_combined_minimum_size().y - main_row.get_combined_minimum_size().y
	var over: float = outside + _right_col.get_combined_minimum_size().y + BOARD_SLACK - room
	if over <= 0.0:
		return
	var cap: int = int(floor(_board.grid_height() - over))
	var current: int = BattlefieldView.height_cap()
	if current >= 0:
		cap = mini(cap, current)
	if BattlefieldView.set_height_cap(maxi(cap, 0)):
		_board.refit()

# The shop closes when you travel on, which is what leaving a shop has always
# meant: the pop-up if it is open, and the button. Also called by _set_shop_here,
# which is replacing one rather than leaving the node — which is why this stays
# separate from _leave_node.
func _clear_shop() -> void:
	if _shop_modal != null and is_instance_valid(_shop_modal):
		_shop_modal.close()
	_shop_modal = null
	_shop_here = &""
	_paint_shop_button()

# Two things want a frame hook: the loot overlay, which has to FOLLOW the board it
# is standing on, and the run clock. One gate for both, so neither can switch the
# other off — which is exactly what happened when each called set_process with
# only its own answer.
func _wants_process() -> bool:
	return (_loot_panel != null and is_instance_valid(_loot_panel)) \
		or (timer_on_page and RunTimer.run_running and not RunTimer.paused)

func _process(_delta: float) -> void:
	_follow_loot_overlay()
	_refresh_split_panel()

# --- the split panel -------------------------------------------------------
#
# A RUN IS A SPEEDRUN WITH UNUSUALLY LONG SPLITS, so it is drawn like one: a row
# per game the run has finished with its time, the game in play at the bottom of
# the list and still moving, and the run's own total under a rule. Under each game
# sit its TRIES — a lost run is banked as its own split (RunTimer), so a game's
# entry reads as the list of how long each attempt at it took, which is the number
# a speedrunner actually wants off a game they died in four times.
#
# It was one line — "⏱ 3:12.4 · try 2: 1:40 · run 23:47" — which is the three
# numbers a split timer shows and none of the shape it shows them in: nothing
# said how long the LAST game took, and a run's worth of splits existed only
# inside OBS.
#
# THE LIST SCROLLS AND THE PANEL DOES NOT GROW. This lives in the left column,
# which is the column that decides whether the page fits 720p (see _build_ui) and
# had ~35px of slack before this was a list at all. So the rows go in a
# ScrollContainer with a hard height, and a twelve-game run scrolls instead of
# pushing the board off the window.
const SPLIT_LIST_HEIGHT := 150

# The strip that lives on the page: ONE ROW, because the column it sits in is as
# tall as the cover beside it and the page it is on fits 720p by about thirty
# pixels. A list here measured 832 of the 625 a window leaves. So the strip is the
# split timer's TOP LINE — the game being timed, its current try, the run — and
# the list it is the top line of opens on ⏱, over the page, where there is room
# for every game and every try at it.
func _build_split_strip() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	row.visible = false

	_split_total = Label.new()
	_split_paused_shown = -1
	_split_total.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split_total.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	_split_total.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	row.add_child(_split_total)

	_split_pause_btn = HoverButton.new()
	_split_pause_btn.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
	_split_pause_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_split_pause_btn.pressed.connect(toggle_timer_pause)
	row.add_child(_split_pause_btn)

	var list_btn := HoverButton.new()
	list_btn.text = "⏱"
	list_btn.tooltip_text = "Every split this run: each game, and each try at it."
	list_btn.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
	list_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	list_btn.pressed.connect(show_splits)
	row.add_child(list_btn)
	return row

# The player's own stop button. The clock counts wall time for as long as the app
# is open, so answering the door should not cost the run twelve minutes.
func toggle_timer_pause() -> void:
	RunTimer.toggle_pause()
	# A paused clock wants no frame hook, and a resumed one wants it back — and
	# the resumed case is why this cannot be left to the next thing that happens
	# to re-gate: with the hook off, nothing else on this page is running to turn
	# it on again.
	set_process(_wants_process())
	_refresh_split_panel()

# The strip, redrawn at frame rate. Reads RunTimer rather than counting anything
# itself — one clock in the build, and the number on screen is the number on the
# stream by construction.
#
# Tenths on the game's split and none on the run's: the moving digit is what says
# the clock is alive, and one of them saying it is enough.
func _refresh_split_panel() -> void:
	if _split_panel == null or not is_instance_valid(_split_panel):
		return
	if not timer_on_page:
		_split_panel.visible = false
		return
	if not RunTimer.run_running and RunTimer.splits.is_empty():
		_split_panel.visible = false
		return
	_split_panel.visible = true
	_split_pause_btn.disabled = not RunTimer.can_pause()
	# THIS RUNS EVERY FRAME while the clock is going, and only the numbers move.
	# A theme override is not a cheap assignment: setting one — even to the colour
	# already there — sends the Label a THEME_CHANGED, and a Label re-shapes its
	# text on that. So the paused look is re-applied when paused flips, not sixty
	# times a second.
	if int(RunTimer.paused) != _split_paused_shown:
		_split_paused_shown = int(RunTimer.paused)
		_split_pause_btn.text = "▶" if RunTimer.paused else "⏸"
		_split_pause_btn.tooltip_text = "The clock is stopped. Nothing else is paused." \
			if RunTimer.paused else "Stop the clock for a break."
		_split_total.add_theme_color_override("font_color",
			UITheme.GOLD if RunTimer.paused else UITheme.TEXT_DIM)

	var parts: Array = []
	if RunTimer.game_running or RunTimer.game_seconds > 0.0:
		parts.append("▸ %s" % RunTimer.format(RunTimer.game_seconds))
		if RunTimer.attempt_splits.size() > 0:
			# The current try, when there have been others — what matters here is how
			# long THIS attempt has been going; the rest are in the list.
			parts.append("try %d  %s" % [RunTimer.attempt_splits.size() + 1,
				RunTimer.format(RunTimer.attempt_seconds)])
	parts.append("RUN %s" % RunTimer.format(RunTimer.run_seconds, 0))
	if RunTimer.paused:
		parts.append("⏸ paused")
	_split_total.text = "   ·   ".join(parts)

# --- the full splits, over the page ----------------------------------------
#
# A RUN IS A SPEEDRUN WITH UNUSUALLY LONG SPLITS, so it reads like one: a row per
# game the run has finished with its time, the game in play still moving at the
# bottom, and the run's total under a rule. Under each game sit its TRIES — a lost
# run is banked as its own split (RunTimer), so a game's entry is the list of how
# long each attempt at it took, which is the number a speedrunner actually wants
# off a game they died in four times.
#
# It is a POPUP rather than part of the page for the reason the strip above is one
# row: the page has no thirty pixels to give, let alone two hundred.
func show_splits() -> Control:
	if _splits_popup != null and is_instance_valid(_splits_popup):
		return _splits_popup
	var panel := _build_splits_popup()
	_splits_popup = panel
	add_child(panel)
	return panel

func _scroll_splits_to_live(scroll: ScrollContainer) -> void:
	if scroll == null or not is_instance_valid(scroll):
		return
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)

func _dismiss_history() -> void:
	if _history_screen != null and is_instance_valid(_history_screen):
		_history_screen.close()
	_history_screen = null

func _dismiss_splits() -> void:
	if _splits_popup != null and is_instance_valid(_splits_popup):
		_splits_popup.queue_free()
	_splits_popup = null

func _build_splits_popup() -> Control:
	var root := Control.new()
	root.top_level = true
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.62)
	root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var wrap := PanelContainer.new()
	wrap.custom_minimum_size = Vector2(420, 0)
	wrap.add_theme_stylebox_override("panel",
		UITheme.panel_box(UITheme.BG, UITheme.GOLD.lerp(UITheme.BORDER, 0.4), 10, 14, 2))
	center.add_child(wrap)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	wrap.add_child(box)

	var title := Label.new()
	title.text = "⏱  SPLITS"
	title.add_theme_font_size_override("font_size", UITheme.FONT_HEAD)
	title.add_theme_color_override("font_color", UITheme.GOLD)
	box.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, SPLIT_LIST_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_split_rows = VBoxContainer.new()
	_split_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split_rows.add_theme_constant_override("separation", UITheme.GAP_NONE)
	scroll.add_child(_split_rows)
	_rebuild_split_rows()
	# OPEN AT THE BOTTOM. The list grows downward and the row that is still moving
	# — the game in play and the try inside it — is the last one, so a long run
	# opens this on its oldest splits with the live one below the fold. Deferred
	# because the scroll cannot be set past a content height the container has not
	# measured yet.
	_scroll_splits_to_live.call_deferred(scroll)

	box.add_child(HSeparator.new())
	var total := Label.new()
	total.text = "RUN   %s" % RunTimer.format(RunTimer.run_seconds, 0)
	total.add_theme_font_size_override("font_size", UITheme.FONT_SUB)
	total.add_theme_color_override("font_color", UITheme.GOLD)
	box.add_child(total)

	var close := HoverButton.new()
	close.text = "Close"
	close.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	close.pressed.connect(_dismiss_splits)
	box.add_child(close)
	return root

# One row per finished game, its tries indented under it, then the game in play.
func _rebuild_split_rows() -> void:
	if _split_rows == null or not is_instance_valid(_split_rows):
		return
	_clear(_split_rows)
	for s in RunTimer.splits:
		var mark: String = {"beaten": "✓", "escaped": "→"}.get(
			String(s.get("outcome", "beaten")), "✗")
		_split_rows.add_child(_split_row("%s %s" % [mark,
			RunTimer.split_name(s.get("id", ""))],
			RunTimer.format(float(s.get("seconds", 0.0)), 0), false))
		_add_try_rows(s.get("attempts", []) as Array, 0)
	if RunTimer.game_running or RunTimer.game_seconds > 0.0:
		_split_rows.add_child(_split_row("▸ %s" % RunTimer.split_name(RunTimer.game_id),
			RunTimer.format(RunTimer.game_seconds), true))
		_add_try_rows(RunTimer.attempt_splits, RunTimer.attempt_splits.size() + 1)
	if _split_rows.get_child_count() == 0:
		_split_rows.add_child(_split_row("no games finished yet", "", false))

# The tries under one game. `live_index` > 0 adds the try still being played at
# the end of the list, which is the one the player is inside.
func _add_try_rows(tries: Array, live_index: int) -> void:
	for i in range(tries.size()):
		_split_rows.add_child(_split_row("        try %d" % (i + 1),
			RunTimer.format(float(tries[i]), 0), false))
	if live_index > 0:
		_split_rows.add_child(_split_row("        try %d" % live_index,
			RunTimer.format(RunTimer.attempt_seconds), true))

# One line: a name on the left, a time hard against the right. `current` marks the
# game (or try) in play, which is the one row worth the accent.
func _split_row(text: String, time: String, current: bool) -> Control:
	var row := HBoxContainer.new()
	var name_lbl := Label.new()
	name_lbl.text = text
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	name_lbl.add_theme_color_override("font_color",
		UITheme.ACCENT if current else UITheme.TEXT_DIM)
	row.add_child(name_lbl)
	var time_lbl := Label.new()
	time_lbl.text = time
	time_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_lbl.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	time_lbl.add_theme_color_override("font_color",
		UITheme.TEXT if current else UITheme.TEXT_DIM)
	row.add_child(time_lbl)
	return row

# Keep the loot overlay on the board when the page moves under it. `item_rect_
# changed` on the board is not enough: a report regrows the LEFT column, which
# shifts the board's GLOBAL rect without its own local rect changing, so the
# signal never fires and the panel drifts off by the difference. Comparing the
# anchor's global rect each frame is a couple of float compares and cannot miss.
func _follow_loot_overlay() -> void:
	if _loot_panel == null or not is_instance_valid(_loot_panel):
		return
	if _stage_panel == null or not is_instance_valid(_stage_panel):
		return
	var now: Rect2 = _stage_panel.get_global_rect()
	if now == _loot_anchor_rect:
		return
	_place_loot_overlay()

# An item bought down there is a pickup like any other, so it comes back through
# GameState.inventory_changed (_on_inventory_changed) exactly as a drop does —
# the shop needs no repaint hook of its own.


# --- the boss round announces itself (§7.1) --------------------------------

# The last thing shown between two games, when the offering that just came back
# is a boss round. It is last on purpose: the event and the shop are the previous
# game's aftermath, and this is about the decision in front of you, so it should
# be the thing still on screen when the popup chain runs out.
#
# Once per round, keyed on the games-played count the round belongs to — the
# offering is redrawn by a bash, a transmute and a scramble as well as by a
# report, and a warning that reopened on each of those would be a warning the
# player learns to click through.
func _maybe_announce_boss() -> void:
	var due: bool = _phase == Phase.SELECT and _boss_due_next() and not GameLoop2.run_over \
		and _boss_notice_for != GameState.spawn_events and _boss_notice == null
	if not due:
		_finish_pending_detour()
		return
	_boss_notice_for = GameState.spawn_events
	var bosses: Array = []
	for choice in _choices:
		if bool(choice.get("boss", false)) and choice.get("enemy") != null:
			bosses.append(choice.get("enemy"))
	_boss_notice = load(BOSS_NOTICE_MODAL_SCRIPT).open(self,
		_boss_notice_tier(), bosses)
	_boss_notice.finished.connect(func():
		_boss_notice = null
		_finish_pending_detour())

# The reward for going back to a game the run had already played and beating it
# this time: +1 Dash (§4).
#
# `by_dash` REFUNDS the charge the trip itself cost, and it is the whole reason
# this takes an argument. The offering prints "⚡ +1 DASH" on a game you have
# played, and the usual way to get back to one is to spend a Dash — the offering
# is three of a hub's twenty neighbours, so the game you want is rarely on the
# table. Spend one to travel, earn one for the clear, and the counter reads
# exactly what it read before: the card promised a charge and the player watched
# nothing happen. The trip is what the Dash paid for; the +1 is what the CLEAR
# pays, and the two are not the same transaction.
#
# Announced on both channels — the toast for the moment, the log for the record —
# because the HUD's Dash counter moving on its own reads as a bug.
func _grant_repeat_dash(game: GameData, by_dash: bool = false) -> void:
	var gained: int = REPEAT_BEAT_DASH + (1 if by_dash else 0)
	GameState.dash_charges += gained
	var msg: String = "Back at %s, and beaten — +%d Dash." % [game.display_name, REPEAT_BEAT_DASH]
	if by_dash:
		msg += " The Dash that took you there comes back too."
	Notifications.notify(msg, DASH_BLUE)
	GameLog.add(msg, DASH_BLUE)

# A try was logged (or taken back): the board shows it. An undo just repaints —
# there's nothing to celebrate about a correction.
func _on_attempt_logged(cost: String, undone: bool) -> void:
	if not undone:
		_board.play_attempt_fx(cost)

# Count an arrival so a later visit to the same game draws a different offering.
func _on_arrived(game_id: StringName) -> void:
	if game_id == &"":
		return
	_visits[game_id] = int(_visits.get(game_id, 0)) + 1
	# The shop bar's button says "Shop" or "Open shop" by where the run stands.
	_paint_shop_bar()

func _exit_tree() -> void:
	GameState.clear_overworld_context(self)
	# Whatever rank reward is still held is told now: no page, no wheel.
	RankRewardQueue.stop_holding(holds_rank_rewards)
	if GameStats.changed.is_connected(_on_stats_changed_for_xp):
		GameStats.changed.disconnect(_on_stats_changed_for_xp)
	# The header bar goes with the page. Leaving its height published would push
	# the main menu's own modals down by a strip that no longer exists.
	ModalScaffold.reserved_top = 0.0
	# The wider canvas belongs to THIS page (see _fit_canvas_to_page). The menu is
	# laid out for the standard one, so it goes back with the screen that asked
	# for it.
	Settings.reset_canvas_width()
	_board.clear_fx()
	_close_enemy_info()
	if TriggerBus.chest_granted.is_connected(_on_chest_granted):
		TriggerBus.chest_granted.disconnect(_on_chest_granted)
	if GameState.mask_granted.is_connected(_on_mask_granted):
		GameState.mask_granted.disconnect(_on_mask_granted)
	# With no page to place it on, a curse dealt from here on is placed by GameState.
	if GameState.curse_offered.is_connected(_on_curse_offered):
		GameState.curse_offered.disconnect(_on_curse_offered)
	if GameState.inventory_changed.is_connected(_on_inventory_changed):
		GameState.inventory_changed.disconnect(_on_inventory_changed)
	if GameState.hp_changed.is_connected(_on_vitals_changed):
		GameState.hp_changed.disconnect(_on_vitals_changed)
	if GameState.stats_changed.is_connected(_on_stats_changed):
		GameState.stats_changed.disconnect(_on_stats_changed)
	if ObjectSystem.objects_changed.is_connected(_sync_object_panel):
		ObjectSystem.objects_changed.disconnect(_sync_object_panel)
	if GameState.gold_changed.is_connected(_on_gold_changed):
		GameState.gold_changed.disconnect(_on_gold_changed)
	if ShopSystem.bar_changed.is_connected(_paint_shop_bar):
		ShopSystem.bar_changed.disconnect(_paint_shop_bar)
	if GameState.current_game_changed.is_connected(_on_arrived):
		GameState.current_game_changed.disconnect(_on_arrived)

# --- reward chests (§8) ---------------------------------------------------

# THE MOST CHESTS ROLLED AT ONCE (the test bot, 9 Dec 2026). Every banked chest
# used to be rolled the moment the page handed chests out, and a run under 12
# Sacred Barks banked 12,289 of them in one report (a grant of 3 at ×4,096): 42 s
# and 1.6 GB before the haul could open, and the session was killed for memory.
# They are rolled a batch at a time now. The rest stay banked (`pending_chests`
# is run state, so a save keeps them) and each answer opens the next batch, so
# every chest is still paid, in the order it was banked. A run without a Bark
# never has this many: a haul is a few chests.
const CHEST_BATCH := 20

# A chest was banked (an enemy drop, a level-up reward, Unstable Genome, …).
# Redeem on the next idle frame so it runs after the current resolve finishes.
func _on_chest_granted(_ctx: Dictionary) -> void:
	call_deferred("_redeem_pending_chests")

# Opens one RewardScreen for the next pending chest; chains to the following
# chest when it closes, so a multi-defeat game shows its rewards back-to-back.
func _redeem_pending_chests() -> void:
	if _reward_open or not is_inside_tree():
		return
	if GameState.pending_chests <= 0:
		# The chests are done; a mask waiting on its choice goes next.
		_redeem_pending_masks()
		return
	# A CHEST BOUGHT ON THE LOCATION SCREEN OPENS OVER IT (the owner, 11 Nov 2026:
	# "let's have the chest pop up above the location screen, specifically for the
	# isaac locations"). Dark Room's "lose 2 Max Health for a Devil Room chest" used
	# to bank the chest and say nothing: the popup is on a CanvasLayer of its own,
	# so the chest either opened UNDERNEATH it or — with a game in play — waited for
	# the game to be reported. Here it is asked the moment it is paid for, above
	# the popup, and closing it lands back on the location with the next trade
	# still on offer. The waits below (a game in play, the haul screen) are about
	# not interrupting the page; this was the player's own press.
	var over_location: bool = _location_popup != null and is_instance_valid(_location_popup) \
		and not _resolving
	# ON THE HAUL SCREEN, if one is up. A chest banked during a report — a level-up
	# reward, Unstable Genome firing on the beat, a status paying out — used to open
	# a RewardScreen as an ordinary child of this page, which is BELOW the
	# post-combat screen's CanvasLayer: the player saw nothing, and then found a
	# reward screen waiting the moment they left. It belongs with the rest of the
	# haul anyway, so it goes there as one more chest section.
	if not over_location and _post_screen != null and is_instance_valid(_post_screen):
		_hand_chests_to_post_game()
		return
	# …AND A CHEST EARNED WHILE THE GAME IS STILL ON WAITS FOR THAT SCREEN (§18).
	#
	# Every tick on the report checklist can pay one: a goal cleared mid-game, a
	# level-up taken, a status objective answered, a card or a wand spent between
	# two of them. Each used to throw a full-screen RewardScreen over the checklist
	# the instant it landed — so a player working down a list of five rows was
	# interrupted four times, made to pick a relic with the list they were reading
	# hidden behind it, and then dropped back to find their place again.
	#
	# They are the same haul as the drop the game itself pays. Holding them until
	# the game is reported puts every relic the evening earned on one screen, in one
	# decision, next to the loot and the chest the kills bought — which is what the
	# haul screen is for. Nothing is lost by waiting: `pending_chests` is run state,
	# it survives a save, and `report` hands the queue over the moment it opens.
	#
	# …AND WHILE THE REPORT IS STILL RESOLVING. `_resolving` is the window between
	# `report` starting and `_end_resolve` opening the haul screen, and by the
	# middle of it `_phase` has already moved to SELECT — so the phase check alone
	# stopped covering this the moment the level-up became a winning-run row and
	# started paying out at the report instead of at the tick. Without it the
	# level-up's chest opens a RewardScreen over a board still playing the resolve
	# back, which is the exact interruption this whole block exists to prevent.
	if not over_location and (_phase == Phase.PLAYING or _resolving):
		return
	# AS LOOT (the owner, 18 Nov 2026: "convert mid-game chests to loot too").
	# Every banked chest is rolled now, as a chest on the reward screen's table is,
	# and offered like any other loot: the same drop screen, where it can be
	# opened on the spot or put in the pack for later. Its gold is paid when it
	# opens (ChestLoot). All at once, one question, CHEST_BATCH chests at most; the
	# answer opens this again for the rest.
	var discovery: int = maxi(0, Stats.get_value(&"discovery"))
	var entries: Array = []
	var taken: int = 0
	while GameState.pending_chests > 0 and taken < CHEST_BATCH:
		taken += 1
		var choices: int = GameState.take_pending_chest()  # -1 none / 0 default / N
		if choices < 0:
			break
		var count: int = choices if choices > 0 \
			else load(REWARD_SCREEN_SCRIPT).BASE_ITEM_CHOICES + discovery
		var pool: String = GameState.last_chest_pool
		var offer: Array = _drops.roll_chest(false, maxi(1, count), pool)
		if not offer.is_empty():
			entries.append(ChestLoot.make(offer, false, pool, true))
	if entries.is_empty():
		_redeem_pending_masks()
		return
	_reward_open = true
	var modal := LootDropModal.open(self, entries, true)
	_side_drop = modal
	# Above the location's popup when that is where it was bought.
	if over_location and modal._layer != null:
		modal._layer.layer = UITheme.Layer.CHOICE + 1
		modal._layer.name = "LocationChestLayer"
	modal.answered.connect(func(taken: Array):
		_reward_open = false
		if _side_drop == modal:
			_side_drop = null
		_drops.note_taken(taken)
		_refresh()
		autosave()
		_redeem_pending_chests())

# A Mysterious Mask was picked up: open its choice when the page is next idle.
func _on_mask_granted() -> void:
	# AT ONCE (the owner, 11 Nov 2026: "after using mysterious mask, I'd like it to
	# show up immediately"). The choice used to wait for the page to be idle — no
	# game in play, no haul screen up — so a mask used mid-game did nothing the
	# player could see until the game had been reported. Deferred one step only so
	# the use that granted it finishes first.
	_redeem_pending_masks.call_deferred(true)

# `now` is the mask asking to be answered the moment it is used: it opens over a
# game in play and over the haul screen. Without it (the page coming idle, the
# chests finishing) the old waits apply.
func _redeem_pending_masks(now: bool = false) -> void:
	if _reward_open or not is_inside_tree() or GameState.pending_masks <= 0:
		return
	# Never over the board playing a report back: that is a second or two, and
	# `_end_resolve` comes back through here.
	if _resolving:
		return
	var on_haul: bool = _post_screen != null and is_instance_valid(_post_screen)
	if not now and (_phase == Phase.PLAYING or on_haul):
		return
	var offer: Array = GameState.mask_offer()
	if offer.is_empty():
		# Every character is already worn (or is the hero): nothing to offer.
		GameState.discard_mask()
		Notifications.notify("Mysterious Mask: there is nobody left to become.",
			UITheme.TEXT_DIM)
		_redeem_pending_masks()
		return
	_reward_open = true
	# Above the haul screen when that is what it is being used from.
	var modal := MaskChoiceModal.open(self, offer,
		UITheme.Layer.POST_COMBAT_CARD if on_haul else UITheme.Layer.EVENT)
	modal.finished.connect(func():
		_reward_open = false
		_refresh()
		autosave()
		_redeem_pending_chests())

# Drain every banked chest onto the post-combat screen. Rolled through the same
# `_roll_chest` a defeated body's drop uses — which is the same pool and the same
# rarity ladder the RewardScreen rolls on (`Data.roll_item_rarity` /
# `reward_item2_pool_of`), so a chest is the same chest whichever surface asks
# about it.
#
# `take_pending_chest` hands back the CHOICE COUNT, where 0 means "the reward
# screen's own default" — BASE_ITEM_CHOICES plus Discovery — so that reading is
# spelled out here rather than collapsed to one card. A chest that offered one
# item where the RewardScreen would have offered three is a silent nerf to every
# level-up in the run.
#
# ALL THE CHESTS GO ON THE TABLE IN ONE GO. The table rebuilds itself whole each
# time something is added to it, so handing it ten chests one at a time built it
# ten times over in one frame, each build bigger than the last — the play bot saw
# 25,000 objects made and dropped in a single frame from it (4 Dec 2026). They are
# rolled first, in the same order off the same stream, and placed together.
#
# …UP TO CHEST_BATCH OF THEM. The rest stay banked and open once the haul
# closes (_on_post_game_finished), a batch at a time.
func _hand_chests_to_post_game() -> void:
	var discovery: int = maxi(0, Stats.get_value(&"discovery"))
	var rolled: Array = []   # [{offer, gold, pool}], in the order they were banked
	var taken: int = 0
	while GameState.pending_chests > 0 and taken < CHEST_BATCH:
		taken += 1
		var choices: int = GameState.take_pending_chest()
		if choices < 0:
			break
		# The chest's gold (Data.chest_gold) is paid when it OPENS now — it lands
		# on the haul's table as a chest (ChestLoot) — except on the fall-back
		# below, which asks about it at once.
		var gold: int = Data.chest_gold(choices)
		var count: int = choices if choices > 0 else load(REWARD_SCREEN_SCRIPT).BASE_ITEM_CHOICES + discovery
		var offer: Array = _drops.roll_chest(false, maxi(1, count), GameState.last_chest_pool)
		if offer.is_empty():
			continue
		rolled.append({"offer": offer, "gold": gold, "pool": GameState.last_chest_pool})
	if rolled.is_empty():
		return
	if _post_screen != null and is_instance_valid(_post_screen):
		_post_screen.add_chests(rolled)
		return
	# The screen is gone: fall back to the queue the page's own modal drains,
	# rather than losing the chests.
	for c in rolled:
		var gold: int = int(c["gold"])
		if gold > 0:
			GameState.change_gold(gold)
			GameLog.add("Chest: +%d gold." % gold, Color(1.0, 0.9, 0.3))
		_drop_queue.append(_drops.rolled_drop(c["offer"], false, String(c["pool"])))
	_pump_drops()

# --- what a card or a relic does to the overworld ---------------------------
#
# TWO MECHANICS, AND THE BANNER OVER THEM USED TO NAME BOTH WHILE HOLDING ONE.
# `overworld card / item actions` sat over seven teleport functions and no item
# actions at all — those lived 300 lines further down, at the tail end of
# `arriving somewhere you did not choose`, which is not what using a relic is
# about. So the file said the item half was somewhere it wasn't and said the
# arrival half was about something it isn't, which is exactly how a split ends
# up cutting a region instead of a mechanic (docs/performance-backlog.md §1).

# --- card teleports (routed here by CardSystem and EffectSystem) -------------

# THE THREE CARD TELEPORTS, AND RIDE THE BUS, ARE ONE MOVE WITH THREE DESTINATIONS
# (docs/cards-design.md §5). Each names a different pool — every Deckbuilder game
# on the map, the nearest shop, the game the run started on — and everything after that
# is identical: escape whatever is in play, pick, log, land ON the game. Written
# once, so the day the escape rule changes it changes for all four.
#
# `req.dest` is "type" (with `game_type`), "shop" or "start".
func card_teleport(req: Dictionary) -> String:
	match String(req.get("dest", "")):
		"shop":
			return _teleport_into(_shop_pool(), "shop",
				"There is no shop on the map to reach.")
		"start":
			# THE ONE FIZZLE THAT IS NOT AN EMPTY MAP. Playing The Fool where the run
			# began is a card spent on a journey of nought steps, and "there is no
			# Starting Game to reach" would be a lie about a game you are standing on.
			return _teleport_into(_start_pool(), "start",
				"You are already standing where the run started."
				if GameState.start_game_id == GameState.current_game_id
				else "The game the run started on is gone from the map.")
		"type":
			var key := StringName(String(req.get("game_type", "")).to_lower())
			return _teleport_into(_type_pool(key), "type",
				"There is no %s game on the map to reach." % String(key), String(key))
	return ""

# Ride the Bus: teleport to a random game of `type_key` that is ON THE MAP.
#
# It used to draw from `Data.all_games()` outright — all 854 of them, the entire
# catalog — which is not what a bus is. The run's map is one connected component
# (RunGraph._prune_to_main_component); everything else is a game this run cannot
# walk to at all, and dropping the player onto one puts them on a node with no
# edges, standing in a game whose offering is empty and whose only way on is
# another teleport. Transmute is the verb for reaching off-map games, and it
# reaches them by playing one from a slot that stays on the route. So the bus goes
# where the roads go: `RunGraph.is_off_map` is the whole filter, and it is the same
# question the Scroll of Teleportation asks by taking its pool off the Amulet's BFS.
#
# Kept as its own entry point because EffectSystem's `teleport_type` handler calls
# it by name and the tests drive it directly; the work is card_teleport's.
func teleport_to_type(type_key: StringName) -> String:
	return card_teleport({"dest": "type", "game_type": String(type_key)})

# Every reachable game of one type. `_reachable` is the shared filter — on the map,
# not this one, not bashed — so the three pools differ only in what they add to it.
func _type_pool(type_key: StringName) -> Array:
	var out: Array = []
	for g in Data.all_games():
		if not (g is GameData) or not _reachable(g.id):
			continue
		if GameLoop2.game_type_key(g) == type_key:
			out.append(g.id)
	return out

# THE HERMIT GOES TO THE NEAREST SHOP, and "nearest" is measured in ROADS
# rather than in anything the map is drawn with: the shop the fewest steps
# from where you are standing. Ties are left in the pool and drawn between,
# because two shops two steps away are two equally good answers and picking the
# first by array order would make the card quietly deterministic.
#
# It went to the nearest of the ten HUB games until §19.7, then the nearest Shop
# node until §19.10; now it is the nearest shop the player has opened, so a run
# with none yet has nowhere for it to go. The card was always about the shop
# rather than the landmark, so it follows the shops.
func _shop_pool() -> Array:
	var here: StringName = GameState.current_game_id
	var dist: Dictionary = RunGraph.bfs_distances(here)
	var best: int = -1
	var out: Array = []
	for gid in ShopSystem.shop_nodes():
		if not _reachable(gid) or not dist.has(gid):
			continue
		var d: int = int(dist[gid])
		if best < 0 or d < best:
			best = d
			out = [gid]
		elif d == best:
			out.append(gid)
	return out

# The Fool goes back to where the run began — one game, or none once it has been
# bashed off the map.
func _start_pool() -> Array:
	var start: StringName = GameState.start_game_id
	return [start] if _reachable(start) else []

# On the map, reachable, and not the square you are already standing on. Every
# teleport pool asks this and no teleport pool asks anything else about a node.
# A game bashed ones have cut off from the Amulet is not reachable either: it has
# no way on (see `loot_teleport_pool`).
func _reachable(gid: StringName) -> bool:
	return gid != &"" and gid != GameState.current_game_id \
		and not GameLoop2.is_bashed(gid) and not RunGraph.is_off_map(gid) \
		and not RunGraph.is_rift_game(gid) \
		and (GameState.goal_game_id() == &"" or steps_to_amulet(gid) >= 0)
		# (never lands in a rift: rifts §7)

# The move itself. Returns the sentence it wrote, for the loot use screen to quote
# (see LootUseModal._do_teleport); "" is never returned, because every path here
# has something to say.
func _teleport_into(pool: Array, flavour: String, nowhere: String,
		type_word: String = "") -> String:
	if pool.is_empty():
		# Nothing to reach says so and spends nothing further — the card is already
		# spent, but a teleport with no route is not a move, and a silent no-op reads
		# as a bug.
		GameLog.add(nowhere, Color(0.8, 0.6, 0.4))
		Notifications.notify(nowhere, Color(0.8, 0.6, 0.4))
		return nowhere
	var dest: StringName = pool[_rng.randi() % pool.size()]
	# THE FARE IS PAID BEFORE THE ARRIVAL IS ANNOUNCED. `travel_to_game` escapes a
	# game in play on the player's behalf, and escaping resolves the board — which
	# can end the run on the way out. Done here, ahead of the log line, so a bus
	# that killed you does not first report you as having got off it somewhere.
	var escaped_out: bool = false
	if _phase == Phase.PLAYING:
		var leaving: GameData = _chosen.get("game")
		# Free of the end-of-game spawn, like every other teleport off a game in
		# play — see `escape_game`'s `free_exit`. A card that picks the run up and
		# puts it somewhere else is not the run handing a game in.
		escape_game(true, true)
		escaped_out = _phase != Phase.PLAYING
		if GameLoop2.run_over or _phase == Phase.OVER:
			return "You escape %s — but you do not get out." % (
				leaving.display_name if leaving != null else "the game")
	var g: GameData = Data.get_game(dest)
	var name: String = g.display_name if g != null else String(dest)
	var landed: String = ""
	match flavour:
		"shop":
			landed = "Walked the quiet road to %s — a shop stands there." % name
		"start":
			landed = "Back to where it started: %s." % name
		_:
			landed = "Rode the bus to %s — a %s game." % [name, type_word]
	# The expensive half said out loud, exactly as the scroll says it (loot_teleport):
	# the board took its turns for the game you were on, and the arrival card is the
	# only screen that sentence reaches.
	if escaped_out:
		landed = "You walk out of the game. " + landed
	GameLog.add(landed, Color(0.5, 0.85, 1.0))
	# Off the bus is ON the game, like every other teleport (see arrive_at_game):
	# the fare bought a move, not a look at somewhere else's offering.
	arrive_at_game(dest, landed)
	return landed

# --- using and aiming an item ------------------------------------------------

# Wand of Wishing: obtain any one item — opens a RewardScreen listing the full
# items2.0 catalog (non-starter) to pick from.
func obtain_any_item() -> void:
	if _reward_open:
		return
	_reward_open = true
	var screen = load(REWARD_SCREEN_SCRIPT).new()
	screen.closed.connect(func():
		_reward_open = false
		_redeem_pending_chests())
	add_child(screen)
	screen.setup_obtain(Data.reward_item2_pool())

# Fire an owned USABLE / CHARGED item from the overworld inventory panel.
func use_item(item: ItemData) -> void:
	if item == null or not GameState.can_fire_item(item):
		return
	if not put_away_pending_use():
		return
	# AN ITEM THAT AIMS IS ARMED HERE AND FIRED ON THE BOARD (Staff of Flame).
	# Nothing is spent by this press: GameState.use_item empties a charged bar the
	# moment it fires, so an item whose effect needs a body picked has to wait for
	# the pick — otherwise cancelling the picker would cost the charge anyway.
	if item.wants_target():
		aim_item(item)
		return
	# SMELTER PICKS A PIECE FIRST (docs/loot-passives.md §16), for the reason an
	# aiming item does: the charge is spent when it fires, so it fires on the pick.
	if item.smelts():
		_open_smelter(item)
		return
	# A non-charged overworld active (Ride the Bus) commits immediately, so spend
	# its use here (use_item defers the spend for cancellable pickers).
	var spend_after: bool = not item.is_charged() and item.overworld_usable
	GameState.use_item(item)
	if spend_after and GameState.inventory.has(item):
		GameState.consume_item_use(item)
	_refresh_items()

# Smelter's pick: the pack's smeltable pieces in a popup, and the item fired on
# the one chosen. Nothing to smelt says so and spends nothing.
var _smelt_modal: SmeltChoiceModal = null
func _open_smelter(item: ItemData) -> void:
	if _smelt_modal != null and is_instance_valid(_smelt_modal):
		return
	var pieces: Array = GameState.smeltable_loot()
	if pieces.is_empty():
		Notifications.notify("%s: nothing in your pack to smelt. It takes a trinket or passive card that works on its own." \
			% item.display_name, SmeltChoiceModal.ACCENT, item.image)
		return
	_smelt_modal = SmeltChoiceModal.open(self, pieces)
	_smelt_modal.chose.connect(func(entry: Dictionary):
		GameState.smelt_target = entry
		GameState.use_item(item)
		GameState.smelt_target = null
		_refresh_items())

# Arm an aiming item over the board: the bodies light up, and the click on one is
# what fires it (see _on_item_aimed). Refused — loudly, and without spending
# anything — when there is nothing out there to point it at, which is the one
# case the pack cannot see from where its button is.
func aim_item(item: ItemData) -> void:
	if _board == null or not is_instance_valid(_board):
		return
	_close_item_card()
	var at_ground: bool = item.target_kind() == &"tile"
	if not _board.begin_item_aim(item):
		# Two different emptinesses (§17): a body-aimed relic has nobody to point
		# at, a ground-aimed one has no square inside the columns it authored — a
		# board narrower than its reach. Both are refused without spending
		# anything, and both say which it was.
		var empty: String = ("The board has no tile %s can reach." % item.display_name
			if at_ground else "Nothing is following you — %s has nothing to aim at."
			% item.display_name)
		GameLog.add(empty, UITheme.TEXT_DIM)
		Notifications.notify(empty, UITheme.TEXT_DIM)
		return
	Notifications.notify("Click a tile to aim %s." % item.display_name
		if at_ground else "Click an enemy to aim %s." % item.display_name,
		UITheme.ACCENT)
	peek_board(true)

# The board handing back an armed item and the body it was pointed at. THIS is
# where it fires and where the charge goes — the instance rides `use_item`'s
# target into the effect ctx, which is how `apply_status … target=enemy` knows
# which body the player meant.
func _on_item_aimed(item: ItemData, instance: int) -> void:
	if item == null or instance <= 0 or not GameState.can_fire_item(item):
		return
	if not GameState.use_item(item, instance):
		return
	var entry: Dictionary = GameLoop2.entry_for(instance)
	var enemy: GoalEnemyData = entry.get("enemy") if not entry.is_empty() else null
	if enemy != null:
		GameLog.add("%s is aimed at %s." % [item.display_name, enemy.display_name],
			BASH_ORANGE)
	_refresh_items()
	if _board != null and is_instance_valid(_board):
		_board.refresh()

# The board handing back an armed item and the CELL it was pointed at (Red Candle,
# §17). The twin of _on_item_aimed above, and deliberately its own function: the
# cell rides `use_item`'s target as a Vector2i, which is how `apply_tile …
# target=tile` knows which square the player meant, and the log names the ground
# rather than a body.
func _on_item_aimed_at_cell(item: ItemData, cell: Vector2i) -> void:
	if item == null or not GameState.can_fire_item(item):
		return
	if not GameState.use_item(item, cell):
		return
	GameLog.add("%s is aimed at column %d, row %d." % [
		item.display_name, cell.x, cell.y + 1], BASH_ORANGE)
	_refresh_items()
	if _board != null and is_instance_valid(_board):
		_board.refresh()


# --- arriving somewhere you did not choose ---------------------------------
#
# A TELEPORT LANDS YOU IN THE GAME, not next to it.
#
# It used to land you in Phase.SELECT: the run moved, a fresh offering was drawn
# around the new node, and the game you had been dropped onto was simply one more
# card — one you were free to walk past. Which made every teleport a free re-roll
# of the offering rather than a move, and left the thing the player had just spent
# a scroll on saying nothing about where they were. "Teleport to a random space"
# means you are somewhere now, and being somewhere in this game means playing the
# game that is there.
#
# So an arrival commits, exactly as `pick` does — the destination's enemy is
# rolled, the node stands its bodies up, the selection shields are granted, and the
# phase goes to PLAYING — and then it puts THE CARD on top of the board: the same
# GameChoiceModal the offering opens, with the cover, the enemy and its goal, the
# shields, and the road on from here. The commit happens first and the card is a
# briefing rather than a question (see `arrival` in GameChoiceModal), because the
# alternative is a modal the player can dismiss into a state where the run is
# standing on a game nobody committed to and no offering is drawn.
#
# `announce` is the line the teleport itself wants said at the top of the card —
# "Teleported to X — 4 steps from the Amulet" — since the card cannot know how you
# got here and the log line alone is the one nobody reads.
# THE MOVE WAITS FOR THE SCREEN THAT ANNOUNCES IT. A teleport used from the use
# screen (LootUseModal) used to move the run the instant it resolved, so the
# board, the map and the next game's card had all changed before the screen that
# said "Teleported to …" came up — the owner, 28 Oct 2026: "have the teleport
# screen popup before the player gets teleported, not after". The use screen
# HOLDS arrivals while it is open (`hold_arrival`) and lets the held one through
# when it closes (`release_arrival`), so the sentence is read first and the move
# follows it. Nothing else holds, so every other caller arrives at once.
var _arrival_held: bool = false
var _held_arrival: Array = []        # [dest, announce] waiting on the use screen

func hold_arrival() -> void:
	_arrival_held = true

func release_arrival() -> void:
	_arrival_held = false
	if _held_arrival.is_empty():
		return
	var held: Array = _held_arrival
	_held_arrival = []
	arrive_at_game(held[0], held[1])

func arrive_at_game(dest: StringName, announce: String = "") -> void:
	if _arrival_held:
		_held_arrival = [dest, announce]
		return
	var game: GameData = Data.get_game(dest)
	if game == null or GameLoop2.run_over or _phase == Phase.OVER:
		return
	if _arrive_home_if_due(dest):
		return
	# The run is being posted off wherever it stood, so anything standing at that
	# node goes with it — the same first move `travel_to_game` and a detour make.
	_leave_node()
	GameState.set_current_game(dest)
	var type_key: StringName = GameLoop2.game_type_key(game)
	var tier: int = _current_tier()
	# A TELEPORT IS NOT A WAY PAST THE BOSSES, and it no longer has to be said
	# here. The capstone is every third SPAWN EVENT (§19.6) and lands on the board
	# from `GameLoop2.note_spawn_event`, so arriving by scroll counts exactly like
	# arriving on foot — this path stopped having a boss decision to make.
	var enemy: GoalEnemyData = _roll_card_enemy(dest, type_key, tier)
	_chosen = {
		"game": game, "enemy": enemy, "slot": dest,
		"boss": false, "amulet": dest == GameState.goal_game_id(),
		"repeat": GameState.has_played_game(game.id),
	}
	_begin_game(game, enemy, tier)
	_arrive_at_shop()
	# You did not spend a Dash to get here, so there is nothing for the return-trip
	# refund to give back (see `_dashed_here`).
	_dash_mode = false
	_dashed_here = false
	if _offering != null:
		_offering.reset_hover_grant()
	if _board != null:
		_board.disarm()
	_phase = Phase.PLAYING
	_populate_play_panel()
	_refresh()
	_scroll_to_top()
	_open_arrival_card(announce)
	autosave()

# The briefing over the board. Same screen the offering's cards open, in the mode
# that has no "Back" and whose one button only takes it down (`arrival`).
#
# It opens UNDER everything the game you left still owes — the haul screen (128),
# its event and a boss notice (123) — on layer 121, so those are read first and
# this is the last thing on the screen when they are done. One is the closing words
# of the game that just ended, the other the opening words of the one that has just
# begun, and that is the order they belong in.
func _open_arrival_card(announce: String = "") -> GameChoiceModal:
	if _chosen.is_empty():
		return null
	var game: GameData = _chosen.get("game")
	if game == null:
		return null
	# A SECOND TELEPORT REPLACES THE FIRST ONE'S CARD. It waits under the haul (121,
	# below), and a scroll can be read on the haul screen: the card for the first
	# place was left up saying "this is the game you are playing now" of a game the
	# run had already been carried off (the test bot, 29 Dec 2026).
	_dismiss_choice_modal()
	var notes: Dictionary = {
		"route": route_note(_chosen),
		"pace": turn_note(_chosen),
		"shields": GameLoop2.shields_for_game(game),
		"enemy_hidden": _enemy_hidden(_chosen),
		"hidden_note": "The Runic Dome hides what's here. You'll see the enemy, its goal and damage as you play.",
		"bodies": _bodies_note(_chosen),
		"arrival": true,
		"arrival_note": announce,
		# UNDER everything the game you just left still owes: the haul screen (128),
		# its event (123) and a boss notice (123). Those are the closing words of the
		# game the teleport walked out of, and this is the opening words of the next
		# one — read in that order, the move tells itself as a story; read the other
		# way round, the player is briefed on a game and then handed three screens
		# about a different one.
		"layer": 121,
		"action_text": "▶  Play %s" % game.display_name,
		"action_tip": "You are already here — go and play it for real, then report back.",
	}
	var modal := GameChoiceModal.open(self, -1, _chosen, notes)
	_choice_modal = modal
	modal.finished.connect(func(): _choice_modal = null)
	return modal

# Move the run to `game_id` outright and rebuild the OFFERING around it: you end
# up standing at the node with a fresh set of cards, having played nothing.
#
# This is no longer how a teleport lands — `arrive_at_game` is, and it commits you
# to the game you were dropped on. What is left here is the two moves that are
# genuinely about position rather than about a game: the returns from a play_game
# detour (§10), where the game has already been reported, and the dev panel's
# jump, which is a debugging tool and has no business rolling an enemy.
#
# A GAME IN PLAY IS ESCAPED ON THE WAY OUT. Ride the Bus used to change where you
# were standing and set the phase back to SELECT by hand, which walked out of the
# game without paying for it: the goal-enemy never followed, the game was still
# credited, and a player mid-game could ride out of anything for free. One rule
# for moving the run off a game, and `escape_game` is it — a spent item IS what
# earns the exit, and it buys the door rather than a pardon.
#
# The door does NOT come with the end-of-game spawn, though (§19.5): that is
# charged for ending a game, and a teleport is the run being carried off one.
# That is the `free_exit` argument below, and every teleport in the file passes it.
#
# `escape_first` is off only for the two returns from a play_game trip (§10),
# which are not teleports: the game they came back from has already been reported.
func travel_to_game(game_id: StringName, escape_first: bool = true) -> void:
	if Data.get_game(game_id) == null:
		return
	if escape_first and _phase == Phase.PLAYING:
		# `free_exit`: the end-of-game spawn is the price of FINISHING a game
		# (§19.5), and being carried off one is not finishing it. Same rule as every
		# other teleport — see `escape_game`.
		escape_game(true, true)
		# The way out can still be the thing that kills you — a burn's bill lands at
		# the report whichever door you left by. A run that ended on the way out has
		# nowhere left to be moved to; the win/lose screen owns the page now.
		if GameLoop2.run_over or _phase == Phase.OVER:
			return
	if _arrive_home_if_due(game_id):
		return
	_leave_node()
	GameState.set_current_game(game_id)
	_phase = Phase.SELECT
	_dash_mode = false
	_chosen = {}
	_build_choices()
	_refresh()

# `play_game tag=<tag>` — the one event token that MOVES the player (§10).
#
# Punch Off's "I Can Take Them" sends you off to a random mecha roguelike. It is
# not a reward and not a goal: you go and play a game that is not on your route,
# it spawns its enemy and runs under the ordinary rules — beating the robots IS
# beating the game — and the payload lands on the far side of it.
#
# What makes it a routing decision rather than a free game is the far side: when
# it resolves you CHOOSE whether to stay there or come back. Which is the exact
# inverse of §1, where a dead end forces the round trip on you.
func _start_play_game(request: Dictionary) -> void:
	# The event's detour is a game of its own, and its report raises this again.
	_after_report = false
	var tag: StringName = StringName(String(request.get("tag", "")).to_lower())
	var dest: StringName = _random_game_with_tag(tag)
	if dest != &"" and _arrive_home_if_due(dest):
		return
	if dest == &"":
		# Nothing in the catalog carries the tag (or everything that does is
		# bashed). Pay the payload anyway rather than swallowing the choice the
		# player already made — they picked the hard option in good faith.
		GameLog.add("No %s game to reach — the payoff lands anyway." % tag, UITheme.ACCENT)
		for eff in request.get("effects", []):
			EffectSystem.apply(eff, {})
		return
	# The run is being posted off this node, so anything standing at it goes.
	_leave_node()
	_play_return_to = GameState.current_game_id
	_play_payload = (request.get("effects", []) as Array).duplicate(true)
	_play_payload_text = String(request.get("effects_text", ""))

	var game: GameData = Data.get_game(dest)
	var tier: int = _current_tier()
	var enemy: GoalEnemyData = _roll_card_enemy(dest, GameLoop2.game_type_key(game), tier)
	_chosen = {
		"game": game, "enemy": enemy, "slot": dest,
		"boss": false, "amulet": dest == GameState.goal_game_id(),
		"repeat": GameState.has_played_game(game.id),
	}
	# `log_shields` false: this path has always granted the armour silently. See
	# _begin_game — kept as it was rather than quietly fixed.
	GameLog.arriving_at = dest
	_begin_game(game, enemy, tier, false)
	GameLog.arriving_at = &""
	GameState.set_current_game(dest)
	_arrive_at_shop()
	_dash_mode = false
	# A detour is posted by an event, not paid for with a charge, so there is
	# nothing for the return-trip Dash to refund at the far end of it.
	_dashed_here = false
	if _offering != null:
		_offering.reset_hover_grant()
	_phase = Phase.PLAYING
	_populate_play_panel()
	_refresh()
	_scroll_to_top()
	GameLog.add("Off to %s — a %s game." % [game.display_name, tag], UITheme.ACCENT)
	autosave()


# The destination pool is EventSystem's, not this screen's: the same list that
# gated the event onto the node in the first place (§10). If these two ever
# disagreed, an event would advertise a detour it could not deliver.
func _random_game_with_tag(tag: StringName) -> StringName:
	var pool: Array = EventSystem.games_with_tag(tag)
	pool.erase(GameState.current_game_id)
	if pool.is_empty():
		return &""
	return pool[_rng.randi() % pool.size()]


# The queued far side of a detour, run once everything else the report owed has
# been shown (the resolve, an event, the shop, a boss warning). Nothing happens
# here unless a detour is actually in flight.
func _finish_pending_detour() -> void:
	if not _pending_detour:
		return
	_pending_detour = false
	_finish_play_game(_detour_beaten)


# The far side of a play_game detour: pay the payload, then offer the choice the
# original event promised — stay here, or go back where you came from. Staying is
# only offered when this game is actually ON the run graph; a game reached by tag
# may be off-map entirely, and standing on a node with no edges is a dead run.
func _finish_play_game(beaten: bool) -> void:
	var payload: Array = _play_payload
	var payload_text: String = _play_payload_text
	var back: StringName = _play_return_to
	_play_payload = []
	_play_payload_text = ""
	_play_return_to = &""
	if beaten:
		for eff in payload:
			EffectSystem.apply(eff, {})
		if payload_text != "":
			Notifications.notify("The detour pays: %s." % payload_text, UITheme.ACCENT)
			GameLog.add("The detour pays: %s." % payload_text, UITheme.ACCENT)
	elif payload_text != "":
		GameLog.add("You walked away — the detour pays nothing.", UITheme.TEXT_DIM)

	var here: StringName = GameState.current_game_id
	var can_stay: bool = not RunGraph.is_off_map(here) and RunGraph.degree(here) > 0
	if not can_stay:
		if back != &"":
			# Not a teleport: the detour has already been reported, so there is no
			# game in play to escape out of on the way home.
			travel_to_game(back, false)
		return
	_ask_stay_or_return(back)


# "Stay, or head back?" — asked with the SAME SCREEN the run asks every other
# where-do-I-go question with: two cover cards on the offering, each opening the
# full card popup (GameChoiceModal) with the route from there drawn as the real
# ladder, the shop and event flags, and your record in the game.
#
# It used to be a ConfirmationDialog with the two game names in a sentence, on the
# grounds that the interesting decision was taking the detour and this was only
# its bookkeeping. That was wrong: it is a ROUTING decision, and the biggest one
# the detour creates — the whole point of being posted off your route is that you
# are now somewhere else, and "is this a better place to carry on from?" cannot be
# answered from two names. A player who is shown the map for every ordinary step
# and a sentence for this one is being asked to guess exactly when it matters.
func _ask_stay_or_return(back: StringName) -> void:
	if back == &"" or Data.get_game(back) == null:
		return
	_return_choice = back
	_phase = Phase.SELECT
	_dash_mode = false
	_chosen = {}
	_build_return_choices()
	_refresh()
	_scroll_to_top()

# The two destinations as offering cards. No enemy is rolled for either: this
# question moves the run, it does not start a game — whichever way it goes, the
# offering at the far end is what picks the next game (and rolls its enemy).
func _build_return_choices() -> void:
	_choices.clear()
	var here: StringName = GameState.current_game_id
	var amulet: StringName = GameState.goal_game_id()
	_rebuild_amulet_distances()
	for gid in [here, _return_choice]:
		var game: GameData = GameLoop2.game_at(gid)
		if game == null:
			continue
		_choices.append({
			"game": game, "enemy": null, "slot": gid,
			"boss": false, "amulet": gid == amulet,
			"repeat": GameState.has_played_game(game.id),
			"stay": gid == here,
		})

func _asking_return() -> bool:
	return _return_choice != &""

# Answer it. Staying needs nothing but the offering rebuilt around where the run
# already stands; heading back is an ordinary teleport to the node it came from.
func _take_return_choice(index: int) -> void:
	if index < 0 or index >= _choices.size():
		return
	var choice: Dictionary = _choices[index]
	var back: StringName = _return_choice
	_return_choice = &""
	var game: GameData = choice.get("game")
	if bool(choice.get("stay", false)):
		GameLog.add("Carried on from %s." % (game.display_name if game != null else "the detour"),
			UITheme.ACCENT)
		_build_choices()
		_refresh()
		autosave()
		return
	travel_to_game(back, false)   # coming home from a detour, not teleporting off a game
	autosave()

# --- the board off the board -------------------------------------------------
#
# EVERY SCREEN THAT COVERS THE BOARD CAN SHOW IT (the owner, 28 Oct 2026). The
# reward screen, Camp, an event, a shop, a game's card, the use screen — each is a
# CanvasLayer over the page, and while one was up the board behind it could not
# be read or reached. Two things went wrong because of that: Pommel Strike played
# off the reward screen armed its target on a board the player could not see, and
# there was no way to look at the battlefield (hover a body, pick a piece up off
# the floor) without leaving the screen first.
#
# So the page PEEKS: every covering layer is hidden, the board underneath is the
# real one with every hover and drag it always had, and a bar in the top-right
# corner says what is going on and has the way Back. Two doors in:
#
#   * the ⚔ COMBAT button, top right, shown whenever something covers the board;
#   * anything that ARMS the board while it is covered — a throw, a weapon, a
#     wand, a card, an aimed relic, a pick of bodies. The screen it was used from
#     comes back by itself once the aim lands or is cancelled.
#
# It hides LAYERS rather than closing screens, so nothing is rebuilt, nothing
# loses its place, and a screen that hid its own panel for an aim (the use
# screen) keeps answering for its own visibility. "Covering" is a layer number:
# from the arrival card (121) up to, not including, the run's header (135). The
# header stays, and so does everything above it (the star chart, a confirm, the
# verdict) — those are not screens the board sits behind.
const PEEK_LAYER := UITheme.Layer.HEADER - 1
const COVER_MIN := UITheme.Layer.MENU_SCREEN
var _peek_layer: CanvasLayer = null
var _peek_bar: Control = null
var _peeked: Array = []              # the CanvasLayers hidden for this peek
var _peek_for_aim: bool = false

func _covering_layers() -> Array:
	var out: Array = []
	for c in get_children():
		if c is CanvasLayer and c != _peek_layer and (c as CanvasLayer).visible:
			var l: int = (c as CanvasLayer).layer
			if l >= COVER_MIN and l < UITheme.Layer.HEADER:
				out.append(c)
	return out

func board_covered() -> bool:
	return not _covering_layers().is_empty()

func is_peeking() -> bool:
	return _peek_bar != null

# Show the board: hide what covers it and put the Back bar up. `for_aim` when an
# aim armed it, so the screens come back on their own when the aim is done.
func peek_board(for_aim: bool = false) -> void:
	if _board == null or not is_instance_valid(_board):
		return
	if is_peeking():
		_peek_for_aim = _peek_for_aim or for_aim
		_paint_peek_bar()
		return
	var cover: Array = _covering_layers()
	if cover.is_empty():
		return
	_peeked = cover
	for l in cover:
		(l as CanvasLayer).visible = false
	_peek_for_aim = for_aim
	_ensure_peek_layer()
	_peek_bar = PanelContainer.new()
	_peek_bar.name = "BoardPeekBar"
	# Its layer is its own, and a theme does not cross a CanvasLayer.
	UITheme.dress(_peek_bar)
	_peek_layer.add_child(_peek_bar)
	_paint_peek_bar()

# Put the covering screens back.
func end_peek() -> void:
	for l in _peeked:
		if is_instance_valid(l):
			(l as CanvasLayer).visible = true
	_peeked = []
	_peek_for_aim = false
	if _peek_bar != null and is_instance_valid(_peek_bar):
		_peek_bar.queue_free()
	_peek_bar = null

# BACK. Over an aim it is the aim's Cancel too — the screen the aim came from is
# the one Back returns to, and a target left armed under it would fire on the next
# click it could not see. A pick a spent scroll waits on cannot be backed out of
# (put_away_pending_use says so), so Back waits for it like everything else does.
func _peek_back() -> void:
	if _board != null and is_instance_valid(_board) and _board.is_aiming():
		if _board.aim_use() == &"pick":
			if not put_away_pending_use():
				return
		else:
			# A throw's screen comes back with the same choice (loot_throw_cancelled).
			_board.disarm()
	end_peek()

func _ensure_peek_layer() -> void:
	if _peek_layer != null and is_instance_valid(_peek_layer):
		return
	_peek_layer = CanvasLayer.new()
	_peek_layer.name = "BoardPeekLayer"
	_peek_layer.layer = PEEK_LAYER
	add_child(_peek_layer)

func _paint_peek_bar() -> void:
	if _peek_bar == null or not is_instance_valid(_peek_bar):
		return
	for c in _peek_bar.get_children():
		_peek_bar.remove_child(c)
		c.queue_free()
	_peek_bar.add_theme_stylebox_override("panel",
		UITheme.panel_box(UITheme.PANEL, UITheme.ACCENT, 8, 8, 2))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP)
	_peek_bar.add_child(row)
	var label := Label.new()
	label.text = "⚔ Choose a target" if _peek_for_aim else "⚔ The battlefield"
	label.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var back := UITheme.confirm_button("◀ Back", Vector2(0, 30), UITheme.FONT_BODY)
	back.name = "PeekBack"
	back.tooltip_text = ("Put the target away and go back to the screen you used it from."
		if _peek_for_aim else "Go back to the screen you were on.")
	back.pressed.connect(_peek_back)
	row.add_child(back)
	_place_top_right(_peek_bar)

func _place_top_right(c: Control) -> void:
	c.reset_size()
	var view: Vector2 = get_viewport_rect().size
	c.position = Vector2(view.x - c.get_combined_minimum_size().x - 12.0,
		ModalScaffold.reserved_top + 8.0)

# NO COMBAT BUTTON (the owner, 18 Nov 2026: "the hide button works as that").
# A screen that covers the board carries its own Hide; peek_board is still how
# an aim shows the board from under the screen it was armed on.

# Once a frame, because the screens that cover the board open and close from a
# dozen places and none of them should have to know about this: end an aim's
# peek once the aim is done, and end any peek whose screens have all gone.
func _tick_board_peek() -> void:
	if not is_inside_tree():
		return
	if is_peeking():
		var aiming: bool = _board != null and is_instance_valid(_board) and _board.is_aiming()
		var any_left: bool = _peeked.any(func(l): return is_instance_valid(l))
		if (_peek_for_aim and not aiming) or not any_left:
			end_peek()
		return

# --- throwing a potion at the board (docs/potions-design.md §4.2) -----------

# The use modal armed a THROW. The picker goes up on the board, the modal takes
# itself off screen, and the click on a square brings it back — so the overworld
# only has to hold the waiting screen and hand it the cell.
#
# Returns false when there is no board to aim at, which the modal turns into a
# fizzle rather than a refusal: a Use button that will not press teaches the
# player the piece is broken (§4.5).
var _throw_modal: Node = null

func begin_loot_throw(modal: Node, entry: Dictionary, piece: Dictionary = {}) -> bool:
	if _board == null or not is_instance_valid(_board):
		return false
	# NOT FROM UNDERNEATH THE DROP SCREEN. A drop is a question with a deadline —
	# take it, use it, or leave it — and it owns the whole screen while it is being
	# answered (§4.3). A picker armed under it would light up squares the player
	# cannot reach, and the offer would sit unanswered while they tried. The bottle
	# is not spent, so the answer is "quaff it here or carry it out", and the modal
	# says which.
	#
	# That was the rule while a covered board could not be shown. It can now (the
	# board off the board, above): the picker goes up, the drop screen is hidden
	# with every other covering screen, and it comes back when the throw lands.
	if not _board.begin_loot_throw(entry, piece):
		return false
	# Still armed once the board has redrawn: an aim put away as it was armed sent
	# its cancel before `_throw_modal` named this screen, so nothing would ever
	# bring the screen back (the play bot, 10 Dec 2026).
	if not _board.is_aiming():
		return false
	_throw_modal = modal
	# THE FULL INVENTORY STEPS ASIDE for an aim (the owner, 20 Nov 2026: using
	# something there keeps you there "unless directed somewhere else") — the
	# board is where the click goes now.
	if full_inventory_open():
		_full_inventory.close()
	# GET OFF THE BOARD. The loot window is a panel that floats OVER the
	# battlefield (§4.3) and the info card is full-screen — a picker armed behind
	# either of them lights up squares the player cannot reach. They are put away
	# rather than left open, which is also the honest reading of what is happening:
	# the pack is closed, the bottle is in your hand, and the next click is where
	# it lands.
	if _loot_window != null:
		_loot_window.open = false
		refresh_loot_window()
	_close_item_card()
	Notifications.notify("Click a square to %s %s." % [
		"swing" if LootSystem.is_weapon(entry) else "zap" if LootSystem.is_wand(entry)
			else "play" if String(entry.get("type", "")) == "card" else "throw",
		LootSystem.display_name(entry)], UITheme.ACCENT)
	peek_board(true)
	return true

# The board handing back a thrown piece and the square it landed on. The modal
# that armed it does the spending — it is the screen holding the piece, the
# echo names and the Health it is about to report against — so this only routes.
#
# A throw with NO modal waiting (a dev grant, a reload mid-aim) is still resolved
# here rather than dropped: the piece was aimed and the player clicked, and the
# only thing missing is somewhere to print the outcome.
func _on_loot_thrown_at_cell(entry: Dictionary, index: int, cell: Vector2i) -> void:
	var modal: Node = _throw_modal
	_throw_modal = null
	if modal != null and is_instance_valid(modal) and modal.has_method("resolve_throw"):
		modal.resolve_throw(cell)
	else:
		var ctx := {"verb": "throw", "target": cell}
		var res: Dictionary = LootSystem.use_entry(entry, ctx) if index < 0 \
			else LootSystem.use_loot(index, ctx)
		for line in res.get("logs", []):
			GameLog.add(String(line), LootSystem.LOOT_COLOR)
	_refresh()
	if _board != null and is_instance_valid(_board):
		_board.refresh()

# The throw was put away without landing. Nothing was spent, so the modal comes
# back to where it was — the player is choosing again, not being told their bottle
# has gone missing.
func _on_loot_throw_cancelled(_entry: Dictionary, _index: int) -> void:
	var modal: Node = _throw_modal
	_throw_modal = null
	if modal != null and is_instance_valid(modal) and modal.has_method("throw_cancelled"):
		modal.throw_cancelled()

# --- one use at a time ------------------------------------------------------

# ONE USE AT A TIME (the owner, 24 Oct 2026). A use that is still waiting for its
# target — an aimed relic, a bottle or a wand or a weapon armed over the board, a
# Push or a Bomb, the Smelter's popup — is PUT BACK when another item or piece of
# loot is used, rather than left armed under it. Before this, an instant item
# (Ride the Bus) fired straight over an armed Staff of Flame and left it waiting,
# so the next click on the board fired a use the player had moved on from.
#
# Every one of those has spent nothing yet (the charge comes off when the click
# lands), so putting it back costs nothing; a throw's use screen is closed rather
# than brought back, since the player has chosen something else. A pick that can
# be backed out of (`on_cancel`) is backed out of.
#
# THE ONE THING THAT CANNOT BE PUT BACK is a pick a piece of loot is waiting on
# AFTER it was spent — a Scroll of Identify asking which piece, a Scare Monster
# asking which body. The scroll is gone and its echoes have fired, so there is no
# "before" to return to. That one is finished first: the new use is refused, and
# says so. False when the new use should not go ahead.
func put_away_pending_use() -> bool:
	var pick: Node = owned_pick()
	if pick != null:
		if not pick.on_cancel.is_valid():
			Notifications.notify("Finish choosing for the piece you already used first.",
				UITheme.TEXT_DIM)
			return false
		pick.cancel()
	if _smelt_modal != null and is_instance_valid(_smelt_modal):
		_smelt_modal.close()
		_smelt_modal = null
	if _board != null and is_instance_valid(_board) and _board.is_aiming():
		# Taken off the overworld first, so the board's cancel does not bring the
		# throw's use screen back up.
		var modal: Node = _throw_modal
		_throw_modal = null
		_board.disarm()
		if modal != null and is_instance_valid(modal) and modal.has_method("put_away"):
			modal.put_away()
	return true

# --- choosing something you own, in the pack (OwnedPick.gd) -----------------

# A use asked "which of your pieces" — destroy, identify, charge, copy — and the
# answer is clicked in the pack and the relic strip themselves, the way a Bomb is
# clicked onto the board. `cfg` is OwnedPick's (candidates, count, exact, by_kind,
# verb, accent); `on_done` gets the chosen things once the count is met.
#
# Returns false when the pick cannot be made HERE, and the caller asks in its own
# screen instead: under the drop modal, which owns the screen while it is answered
# (the throw's reason), or when a candidate is not somewhere a click can reach it.
const OWNED_PICK_SCRIPT := "res://scripts/redesign2/OwnedPick.gd"
var _owned_pick: Node = null

func begin_owned_pick(cfg: Dictionary, on_done: Callable) -> bool:
	# UNDER A DROP SCREEN (a payout, a curse being placed), the pick is hosted in
	# THAT screen's pack (LootDropModal.host_pick) rather than refused: the
	# owner, 15 Nov 2026, read a Scroll of Identify on the "You are cursed" screen
	# and got a picker of the use modal's own instead of the pack.
	var host = null
	var drop: Node = _drop_screen()
	if drop != null:
		if not drop.has_method("can_host_pick") or not drop.can_host_pick():
			return false
		host = drop
	# Nor under the post-game screen: it covers the page, so a pick in the page's
	# pack was invisible there — a Scroll of Identify read on the rewards screen
	# showed nothing until the player was back on the run (owner, 5 Nov 2026). The
	# use modal asks with its own picker instead.
	if _post_screen != null and is_instance_valid(_post_screen):
		return false
	var candidates: Array = cfg.get("candidates", [])
	if candidates.is_empty():
		return false
	var any_loot: bool = false
	for c in candidates:
		if c is ItemData:
			# The relic strip is under the drop screen: nothing there to click.
			if host != null or not GameState.inventory.has(c):
				return false
		elif c is Dictionary:
			if not GameState.loot_items.any(func(x): return is_same(x, c)):
				return false
			any_loot = true
		else:
			return false
	cancel_owned_pick()
	var pick: Node = load(OWNED_PICK_SCRIPT).new()
	# A pick that may be backed out of (cfg.on_cancel) tidies the page the way an
	# answered one does before the opener hears about it.
	var on_cancel: Callable = cfg.get("on_cancel", Callable())
	if on_cancel.is_valid():
		cfg = cfg.duplicate()
		cfg["on_cancel"] = func():
			_owned_pick = null
			if host != null and is_instance_valid(host):
				host.end_pick()
			on_cancel.call()
			_refresh_items()
	pick.setup(cfg)
	pick.on_change = _refresh_items
	pick.on_done = func(chosen: Array):
		_owned_pick = null
		if host != null and is_instance_valid(host):
			host.end_pick()
		on_done.call(chosen)
		_refresh_items()
	_owned_pick = pick
	add_child(pick)
	if host != null:
		pick.layer = host.pick_layer()
		pick.on_change = func():
			if is_instance_valid(host):
				host.host_pick(pick)
			_refresh_items()
		host.host_pick(pick)
		return true
	# The pack is where the clicks go, so it opens; the relic card would sit over
	# the strip, so it goes.
	if any_loot and _loot_window != null:
		_loot_window.open = true
	_close_item_card()
	_refresh_items()
	return true

# The pick under way, or null. What the loot grid and the pack strip ask as they
# draw.
func owned_pick() -> Node:
	if _owned_pick != null and (not is_instance_valid(_owned_pick) or _owned_pick.is_finished()):
		_owned_pick = null
	return _owned_pick

# The same pick, of BODIES on the board (Scare Monster's "which to Stun"): the
# candidates are instance handles, the board lights them, and a click on one is
# the choice — the Bomb's own gesture. False with no board to pick on, and the
# caller asks in its own screen.
func begin_board_pick(cfg: Dictionary, on_done: Callable) -> bool:
	if _board == null or not is_instance_valid(_board):
		return false
	var candidates: Array = cfg.get("candidates", [])
	if candidates.is_empty():
		return false
	cancel_owned_pick()
	# Nothing else is armed while the board is answering.
	_board.disarm()
	var pick: Node = load(OWNED_PICK_SCRIPT).new()
	# A pick that may be backed out of (cfg.on_cancel — the Old Beggar's) puts the
	# board back the way an answered one does before the opener hears about it.
	var on_cancel: Callable = cfg.get("on_cancel", Callable())
	if on_cancel.is_valid():
		cfg = cfg.duplicate()
		cfg["on_cancel"] = func():
			_owned_pick = null
			if _board != null and is_instance_valid(_board):
				_board.end_body_pick()
			on_cancel.call()
			_refresh()
	pick.setup(cfg)
	pick.on_change = func():
		if _board != null and is_instance_valid(_board):
			_board.refresh()
	pick.on_done = func(chosen: Array):
		_owned_pick = null
		if _board != null and is_instance_valid(_board):
			_board.end_body_pick()
		on_done.call(chosen)
		_refresh()
	_owned_pick = pick
	add_child(pick)
	_board.begin_body_pick(pick)
	# Off the board, as for a throw: the loot window floats over it.
	if _loot_window != null:
		_loot_window.open = false
		refresh_loot_window()
	_close_item_card()
	_board.refresh()
	# Shown, if a screen covers it — the bodies are what is being chosen between.
	peek_board(true)
	return true

# Put a pick away WITHOUT answering it — only for a pick being replaced, or a page
# being torn down. A pick the player started is finished by them.
# --- camp: the end-of-session rest (scripts/runtime/Camp.gd) -----------------

var _camp_screen: Control = null
# Where a made camp leaves for. Unset, the main menu; a test sets it so the page
# is not torn down under it.
var camp_exit: Callable = Callable()

# Opens the camp's two cards, or says why it cannot. Returned for tests. Reached
# from the doors out (prompt_quit, the Main menu entry): a camp is the last thing
# a session does. The cards are the ones already dealt, if any (Camp.current_deal),
# so backing out and coming back cannot reroll them.
func open_camp() -> Control:
	var camp = load(CAMP_SCRIPT)
	var why: String = camp.why_not()
	if why != "":
		Notifications.notify(why, UITheme.TEXT_DIM)
		return null
	if _camp_screen != null and is_instance_valid(_camp_screen):
		return _camp_screen
	_camp_screen = load(CAMP_SCREEN_SCRIPT).open(self, camp.current_deal(_rng))
	_camp_screen.chose.connect(camp_choose)
	return _camp_screen

# A card was taken, and pays — on the spot for Rest and Brace, by a pick in the
# pack for Study and Tinker (the click there is the choice, as for a Scroll of
# Identify), and through the loot offer for Draft, so a full pack is asked rather
# than refused. The camp is SPENT when the card pays, not before: a Study or
# Tinker pick carries a Back, and backing out (or a Study's Done with nothing
# picked) returns you to the run with the camp and its deal still waiting.
func camp_choose(opt: Dictionary) -> void:
	var camp = load(CAMP_SCRIPT)
	var id: StringName = StringName(opt.get("id", &""))
	match id:
		camp.REST:
			camp.spend()
			_camp_made(camp.rest())
		camp.SHIELD:
			camp.spend()
			_camp_made(camp.brace())
		camp.CARD:
			camp.spend()
			_camp_draft(camp.CARD_COUNT)
		camp.IDENTIFY:
			var unknown: Array = LootSystem.carried_unidentified()
			var study := func(chosen: Array):
				camp.spend()
				_camp_made(ScrollSystem.identify_loot_chosen(chosen))
			if unknown.is_empty():
				camp.spend()
				_camp_made("There was nothing to study.")
			elif not begin_owned_pick({"candidates": unknown, "count": 1, "exact": false,
					"by_kind": true, "verb": "identify", "on_cancel": _camp_backed_out},
					func(chosen: Array):
						if chosen.is_empty():
							_camp_backed_out()
						else:
							study.call(chosen)):
				study.call([unknown[_rng.randi_range(0, unknown.size() - 1)]])
		camp.CHARGE:
			var things: Array = camp.chargeable()
			var tinker := func(thing):
				camp.spend()
				_camp_made(CardSystem.charge_chosen(thing, camp.CHARGE_AMOUNT))
			if things.is_empty():
				camp.spend()
				_camp_made("There was nothing to charge.")
			elif not begin_owned_pick({"candidates": things, "count": 1, "exact": true,
					"verb": "give %d charges" % camp.CHARGE_AMOUNT,
					"on_cancel": _camp_backed_out},
					func(chosen: Array): tinker.call(chosen[0])):
				tinker.call(things[_rng.randi_range(0, things.size() - 1)])

# Draft: the card is offered on its own loot screen rather than through the drop
# queue, so the camp knows when it has been answered — the run is saved with the
# card in the pack (or turned down), and only then left.
func _camp_draft(n: int) -> void:
	var entries: Array = []
	for _i in range(n):
		var entry: Dictionary = GameState.roll_loot_entry("card")
		if not entry.is_empty():
			entries.append(entry)
	if entries.is_empty():
		_camp_made("There was no card to draft.")
		return
	var modal := LootDropModal.open(self, entries, true)
	_side_drop = modal
	modal.answered.connect(func(taken: Array):
		if _side_drop == modal:
			_side_drop = null
		_drops.note_taken(taken)
		_camp_made("You draft a card." if not taken.is_empty() else "You let the card go."))

# Backed out of a Study or Tinker pick: nothing is spent, and the exit with it.
func _camp_backed_out() -> void:
	Notifications.notify("Back to the run. The camp is still yours to make on the way out.",
		UITheme.TEXT_DIM)
	_refresh()

# The camp's last word: log it, save the run, and leave it — a camp is made on
# the way out.
func _camp_made(line: String) -> void:
	GameLog.add("Camp: %s" % line, UITheme.SUCCESS)
	autosave()
	Notifications.notify("Camp made. %s The run is saved." % line, UITheme.SUCCESS)
	if camp_exit.is_valid():
		camp_exit.call()
	else:
		get_tree().change_scene_to_file("res://scenes/menu/MainMenu.tscn")

# A USE THE RUN LEFT OPEN GOES WITH IT (the test bot, 9 Dec 2026). A piece's use
# screen opened as the run died (a death checked a frame later, after a pill)
# stayed on the page under the verdict and into the next run, which started
# with the old run's Cleave asking to be played. Everything a use can leave
# waiting is put away, with nothing spent and no callbacks: the aim on the
# board, the use screens, a pick in the pack, the Smelter's popup. Called as the
# verdict opens and again as a run starts.
func _dismiss_uses() -> void:
	_throw_modal = null
	if _board != null and is_instance_valid(_board) and _board.is_aiming():
		_board.disarm()
	for m in get_tree().get_nodes_in_group(LOOT_USE_MODAL_GROUP):
		if is_instance_valid(m) and m.has_method("dismiss"):
			m.dismiss()
	cancel_owned_pick()
	if _smelt_modal != null and is_instance_valid(_smelt_modal):
		_smelt_modal.close()
	_smelt_modal = null

func cancel_owned_pick() -> void:
	if _owned_pick != null and is_instance_valid(_owned_pick):
		_owned_pick.queue_free()
	_owned_pick = null
	var drop: Node = _drop_screen()
	if drop != null and drop.has_method("end_pick"):
		drop.end_pick()
	if _board != null and is_instance_valid(_board):
		_board.end_body_pick()

# Bash the offered game at `index` (§4): destroy it out of the pool for the rest of
# the run — it is never offered again — and REFILL its slot from the same pool the
# offering is drawn from, i.e. another game connected to where the player is
# standing (_backfill_id_for). The replacement gets its own freshly-rolled
# goal-enemy while the untouched cards keep theirs. When this node has no other
# connection left to give, the slot simply goes: bashing is destruction, not a
# guaranteed reroll.
#
# Three bashes are refused outright. Two because they end the run rather than
# shape it: the AMULET game (destroying the goal makes the run unwinnable) and the
# LAST card on the board with nothing to replace it (destroying it leaves nowhere
# to travel).
#
# THE THIRD WAS A CHAMPION NODE (§7.1): a boss could not be bashed out of the
# road, though a SCRAMBLE could redraw it. §19.10 retired the node kinds, so the
# Amulet is the only card refused on these grounds, and it keeps its own
# sentence because its reason is the bigger one.
# Returns whether the bash actually happened, so an AIM that was refused can stay
# armed and be pointed at another card (see `open_choice`) — the player has spent
# nothing, and disarming them for aiming at the Amulet would make a warning feel
# like a punishment.
func bash_choice(index: int) -> bool:
	if _asking_return():
		return false
	if _phase != Phase.SELECT or index < 0 or index >= _choices.size():
		return false
	var choice: Dictionary = _choices[index]
	var slot: StringName = choice["slot"]
	var game: GameData = choice["game"]
	if bool(choice.get("amulet", false)):
		var amulet_msg: String = ("%s is the way home — bashing it would end the run's goal."
			if GameState.carrying_amulet else
			"%s holds the Amulet — bashing it would end the run's goal.") % game.display_name
		GameLog.add(amulet_msg, UITheme.DANGER)
		Notifications.notify(amulet_msg, UITheme.DANGER)
		return false
	# A RIFT KEY CARD (docs/rifts-design.md §8): Bash knocks its game out of the pool
	# and the card is dealt again with another, the rift still waiting to be opened.
	if choice.has("rift_key"):
		if GameState.bash <= 0:
			return false
		GameState.bash -= 1
		if not GameLoop2.bashed.has(game.id):
			GameLoop2.bashed.append(game.id)
		_build_choices()
		_refresh()
		GameLog.add("Bashed %s out of the rift — another game waits behind it." % game.display_name,
			BASH_ORANGE)
		return true
	# A RIFT KEEPS ITS PLACE (docs/rifts-design.md §7): Bash swaps the game inside
	# it for another rift game, so the route keeps the width its card promised.
	# Only when the rift pool has nothing left does it fall through and close.
	if RunGraph.is_rift_game(slot):
		var inside: GameData = GameLoop2.bash_rift(slot)
		if inside != null:
			_slot_enemies.erase("%s>%s" % [String(slot), String(game.id)])
			_build_choices()
			_refresh()
			GameLog.add("Bashed %s — the rift stays open, and %s comes through it instead."
				% [game.display_name, inside.display_name], BASH_ORANGE)
			Notifications.notify("Bashed %s → %s (rift)" % [game.display_name, inside.display_name],
				BASH_ORANGE)
			return true
	# Resolved BEFORE the bash, while the slot is still on the board.
	var replacement: StringName = _backfill_id_for(slot)
	# A RIFT CARD IS NOT SOMEWHERE ELSE TO GO. A Rift Key's cards lead two games on
	# along the ordinary roads, so with the last of those shut they go too: a dead
	# end with a key in hand let its one game be bashed and left the offering empty
	# for good (the test bot, 29 Dec 2026).
	var others: Array = _choices.filter(func(c):
		return StringName(c["slot"]) != slot and not c.has("rift_key"))
	if replacement == &"" and others.is_empty():
		var stuck_msg: String = "Nothing else connects to here — bashing %s would leave nowhere to go." % game.display_name
		GameLog.add(stuck_msg, UITheme.DANGER)
		Notifications.notify(stuck_msg, UITheme.DANGER)
		return false
	if not GameLoop2.bash_game(slot):
		return false
	# A transmute on the destroyed slot dies with it, and so does its cached enemy.
	GameLoop2.transmuted.erase(slot)
	_slot_enemies.erase("%s>%s" % [String(slot), String(game.id)])
	_build_choices()
	_refresh()
	if replacement != &"":
		var repl: GameData = Data.get_game(replacement)
		var repl_name: String = repl.display_name if repl != null else String(replacement)
		GameLog.add("Bashed %s — %s takes its place." % [game.display_name, repl_name],
			BASH_ORANGE)
		Notifications.notify("Bashed %s → %s" % [game.display_name, repl_name],
			BASH_ORANGE)
	else:
		GameLog.add("Bashed %s — nothing else connects here, so the slot goes with it." % game.display_name,
			BASH_ORANGE)
	return true

# Transmute the offered game at `index` (§4): swap it for a random off-graph game
# of the same type — or, for a Traditional game, of any OTHER type, since trading
# one long haul for another is no relief. Allowed on a boss round — the
# replacement game still spawns a boss, because boss-ness follows the difficulty
# gate rather than the game.
# Returns whether the swap happened, for the same reason bash_choice does: a
# refused aim keeps the charge and keeps the verb up.
func transmute_choice(index: int) -> bool:
	if _asking_return():
		return false
	if _phase != Phase.SELECT or index < 0 or index >= _choices.size():
		return false
	var slot: StringName = _choices[index]["slot"]
	# A RIFT KEY CARD transmutes into another rift game (§7, §8): the card is dealt
	# again without this one, its destination kept.
	if _choices[index].has("rift_key"):
		if GameState.transmute <= 0:
			return false
		GameState.transmute -= 1
		_key_skip[slot] = true
		_build_choices()
		_refresh()
		return true
	var on_map: Array = []
	for c in _choices:
		on_map.append(c["slot"])
	var repl: GameData = GameLoop2.transmute_game(slot, on_map)
	if repl == null:
		return false
	# GameLoop2 records the paste against the NODE, so it survives moving on,
	# scrambling, and saving — the spot plays that game for the rest of the run.
	_build_choices()
	_refresh()
	return true

# Push a following enemy one space (Manager's verb, §7.2): spend a Push charge to
# shove it back (delaying its next attack by a game), forward, or across into
# another lane. Targets a stacked follower by instance; GameLoop2.push guards the
# charge, the membership and the room in the destination, so a no-op just leaves
# the board unchanged.
#
# `dir` defaults to BACK for the callers that predate the four directions — the
# enemy info card's single button and the headless harness.
func push_follower(instance: int, dir: Vector2i = GameLoop2.PUSH_BACK) -> void:
	# Where everyone stood BEFORE the shove, so the board can slide them to where
	# it left them rather than repainting them there (BattlefieldView.animate_push).
	var before: Dictionary = _board.capture_positions() if _board != null else {}
	if GameLoop2.push(instance, dir):
		_refresh_unless_painted()
		if _board != null:
			_board.animate_push(before)

# Push a FROZEN BODY (Freeze) as far as it slides: its one free push, or a Push
# charge once that is spent (GameLoop2.push_frozen decides).
func push_frozen(cell: Vector2i, dir: Vector2i) -> void:
	if GameLoop2.push_frozen(cell, dir) > 0:
		_refresh_unless_painted()

# Bomb a following enemy (§4): spend a Bomb charge to deal it 1 damage (no drop
# when that kills it). A boss can be bombed but takes none of the damage, so the
# charge only buys Sticky Bombs' stun there. GameLoop2.bomb guards the charge.
func bomb_follower(instance: int) -> void:
	if GameLoop2.bomb(instance):
		_refresh_unless_painted()

# A bomb spent on GROUND rather than on a body (§17). The board hands back the
# square; the loop spends the charge and sets the blast off there, which is worth
# doing on an empty cell whenever the pack has made a bomb leave something behind
# (Hot Bombs) or reach past its own square (Brimstone).
func bomb_cell(cell: Vector2i) -> void:
	if not GameLoop2.bomb_cell(cell):
		return
	GameLog.add("A bomb goes off at column %d, row %d." % [cell.x, cell.y + 1],
		BASH_ORANGE)
	_refresh_unless_painted()

# --- enemy info card ------------------------------------------------------

# The board reports a clicked enemy; the card is opened HERE because it dims the
# whole screen and the board itself lives inside the scrolling page.
func _show_enemy_info(entry: Dictionary, col: int) -> void:
	_close_enemy_info()
	var card := EnemyInfoCard.new()
	card.push_requested.connect(push_follower)
	card.bomb_requested.connect(bomb_follower)
	card.closed.connect(func(): _info_popup = null)
	_info_popup = card
	add_child(card)
	card.setup(entry, col)

func _close_enemy_info() -> void:
	if _info_popup != null and is_instance_valid(_info_popup):
		_info_popup.close()
	_info_popup = null

# --- the fallen (§7.6) ----------------------------------------------------

# THE GRAVEYARD PANEL: every enemy this run has put down, clickable, with a note
# box on each. Opened here rather than inside the board for the same reason the
# enemy card is — it dims the whole screen, and the board lives inside a
# scrolling page that cannot cover it.
#
# Public so a headless test can open it without a click.
func show_graveyard() -> Node:
	# A TAB OF THE HISTORY NOW (the owner, 11 Nov 2026), not a panel of its own
	# opened from a button over the grid.
	var screen = open_history()
	screen.show_tab(&"fallen")
	return screen

# THE FULL INVENTORY: every item, the loot pack, the stats and the resources on
# one screen over the page, opened from the button beside the mini pack.
#
# Public so a headless test can open it without a click.
func show_full_inventory() -> Node:
	if _full_inventory != null and is_instance_valid(_full_inventory):
		return _full_inventory
	var panel = load(FULL_INVENTORY_SCRIPT).new()
	panel.closed.connect(func(): _full_inventory = null)
	_full_inventory = panel
	add_child(panel)
	panel.setup(self)
	return panel

# THE FULL INVENTORY OVER THE MAP, for a look mid-hop (RunMapModal.peek_inventory):
# on a layer of its own above the map window, which is itself above the page the
# ordinary one is drawn on. The hop holds until it closes.
func peek_inventory() -> Node:
	var layer := CanvasLayer.new()
	layer.name = "InventoryPeek"
	layer.layer = UITheme.Layer.PEEK
	add_child(layer)
	var panel = load(FULL_INVENTORY_SCRIPT).new()
	panel.closed.connect(layer.queue_free)
	UITheme.dress(panel)    # a theme does not cross a CanvasLayer
	layer.add_child(panel)
	panel.setup(self)
	return panel

# THE COMPLETED PANEL: every goal this run has already answered, opened off the
# head of the checklist (ReportChecklist._verify_head). The graveyard's twin, and
# opened the same way and for the same reason — it dims the whole screen, and the
# checklist lives inside a scrolling page that cannot cover it.
#
# Public so a headless test can open it without a click.
func show_completed_goals() -> Node:
	if _completed_popup != null and is_instance_valid(_completed_popup):
		return _completed_popup
	var panel = load(COMPLETED_GOALS_PANEL_SCRIPT).new()
	panel.closed.connect(func(): _completed_popup = null)
	_completed_popup = panel
	add_child(panel)
	panel.setup()
	return panel

# --- offering construction ------------------------------------------------

# Whether the upcoming selection is a boss round (§7.1). THE BOSS IS THE LAST GAME
# OF ITS OWN TIER BAND: a band is GAMES_PER_TIER games, the first of them are
# ordinary enemies at that tier and the last is the boss that closes it. So the
# run reads Low, Low, LOW BOSS | Medium, Medium, MEDIUM BOSS | High, High, HIGH
# BOSS | Insane, Insane, INSANE BOSS, and on round the band repeats at the cap.
#
# IT USED TO BE THE GAME THAT CROSSED THE GATE — `gp % GAMES_PER_TIER == 0`, a
# boss standing BETWEEN two bands rather than inside one. That made the opening
# band four games long (three Low enemies and then a Low boss) while every band
# after it was three, and it put the first boss on encounter 4. Now every band is
# the same three games and the first boss is encounter 3, which is the whole of
# what makes the climb quicker: encounter 4 is a Medium enemy where it used to be
# the Low boss, and every rung after it arrives one game sooner.
# WHETHER THE NEXT SPAWN CLOSES THE BAND (§19.6) — which is what the warning is
# for, since it has to arrive while the player can still decide something.
#
# It used to ask `is_boss_game(games_played)`: "is the game about to be chosen a
# boss round", back when the boss rode the offering as a card's own enemy. The
# capstone lands on the BOARD now and belongs to the spawn rather than to the
# game, so the question is one step ahead of the counter rather than one behind
# it. (While the node kinds lasted, an Event or a Shop node spawned nothing and
# did not bring it closer; since §19.10 every game stands bodies.)
#
# Keyed on `spawn_events` rather than `games_played` everywhere it is used, so a
# bash, a transmute or a scramble redrawing the offering cannot re-announce the
# same band.
func _boss_due_next() -> bool:
	return RunDifficulty.is_boss_spawn(GameState.spawn_events + 1)

# The tier the boss warning names: the one the NEXT spawn event steps the run up
# to, since the warning is raised before that spawn happens. It used to name
# `_current_tier()`, the tier being LEFT — so the first warning of every run read
# "The run steps up to Low" on a run that was already Low. Empty once the ladder
# is capped (Insane): the capstone still lands every band there, but nothing
# steps, and the warning should not claim it does.
func _boss_notice_tier() -> String:
	var next: int = RunDifficulty.tier_for(GameState.spawn_events + 1)
	if next <= _current_tier():
		return ""
	return RunDifficulty.tier_name(next)

# The difficulty tier of the CURRENT offering — the plain ladder, for a boss round
# exactly as for any other.
#
# THE BOSS NEEDS NO SPECIAL CASE ANY MORE, and that is the point of moving it. It
# used to roll at `tier_for(games_played - 1)`, one below the normal formula,
# because a boss sat on the crossing: at `gp == GAMES_PER_TIER` the plain formula
# already reads the NEXT tier, so a boss meant to cap the band just played had to
# be walked back a game by hand. A boss inside its band is simply at its band's
# tier, and `tier_for` says so on its own. Once the run reaches Insane the cap
# holds and the Insane band repeats, boss and all.
func _current_tier() -> int:
	return RunDifficulty.current_tier()

# How many game cards the offering shows: the base three plus whatever
# "game_choices" bonus the run has been granted (never below one, or there'd be
# nothing to pick). Items / effects widen the offering through this.
func offer_count() -> int:
	return maxi(1, BASE_OFFER_COUNT + GameState.game_choice_bonus)

# The limited offering for the current position: reachable, non-bashed games in a
# stable position-seeded order, capped at offer_count(), with the amulet always
# kept when it's reachable. Stable so bashing/transmuting one card doesn't
# reshuffle the rest — only a Scramble (which bumps _scramble_salt) re-draws it.
func _offered_ids() -> Array:
	var amulet: StringName = GameState.goal_game_id()
	var nbrs: Array = _sorted_neighbors()
	# Dash (§4) bypasses the cap — every connected game is a valid target.
	#
	# And it is the one offering that is a LIST rather than a hand of cards: a hub
	# has twenty connections, so the Dash panel is twenty covers deep and the
	# question stops being "which of these three" and becomes "is the game I have
	# in mind in here". A seeded shuffle is exactly wrong for that — it is there to
	# stop a three-card offering feeling like a menu, and this one IS a menu. Sorted
	# by name, a player looking for a particular game can find it by eye.
	if _dash_mode:
		return _dash_list(nbrs)
	var cap: int = offer_count()
	if amulet in nbrs and nbrs.size() > cap:
		nbrs.erase(amulet)
		nbrs.push_front(amulet)
	return _guarantee_onward(nbrs.slice(0, cap), nbrs)

# The hub rule (HUB_CONNECTIONS / ONWARD_CONNECTIONS): standing on a hub, at least
# one offered card must lead somewhere. If the seeded slice came up all dead ends,
# swap the first onward game from the rest of the pool into the LAST slot — last
# so the amulet, which _offered_ids pushed to the front precisely so the cap can
# never hide it, is the one card this can't displace.
#
# `offered` is returned unchanged whenever the rule doesn't apply: off a hub, when
# a card already leads onward, or when this hub genuinely has no onward neighbour
# left (every one of them bashed or a dead end) — the guarantee promises a card
# that exists, not one invented for the occasion.
func _guarantee_onward(offered: Array, pool: Array) -> Array:
	if RunGraph.degree(GameState.current_game_id) <= HUB_CONNECTIONS:
		return offered
	for gid in offered:
		if RunGraph.degree(gid) > ONWARD_CONNECTIONS:
			return offered
	for gid in pool:
		if offered.has(gid) or RunGraph.degree(gid) <= ONWARD_CONNECTIONS:
			continue
		offered[offered.size() - 1] = gid
		return offered
	return offered

# Every game connected to where the player stands that is still in the pool, in
# the offering's stable order. This IS the pool an offered slot is drawn from — so
# it's also the pool a BASHED slot is refilled from (see _backfill_id_for): a
# destroyed game is replaced by another game connected to the same node, not by
# something off the route.
# The Dash panel's list: every connected game, narrowed by the panel's own search
# and type filter and put in the panel's own order. Forwards, both of them —
# `DashFilterBar` owns the filter and the values it runs on.
func _dash_list(nbrs: Array) -> Array:
	# A RIFT is not a Dash target (docs/rifts-design.md §7): Dash names a game the
	# player has in mind, and a rift game is one nobody routed to on purpose.
	return _dash.filter(nbrs.filter(func(gid): return not RunGraph.is_rift_game(StringName(gid))))

# Take the Dash panel back to the state it opens in. Called when a Dash is opened
# and when one is put down, so a search typed into one Dash can never quietly
# shorten the next.
func _reset_dash_filters() -> void:
	_dash.reset()

# What the panel is showing versus what it could show — read by the filter row's
# count, and by the tests, so neither has to re-derive it.
func dash_visible_count() -> int:
	return _choices.size() if _dash_mode else 0

func dash_total_count() -> int:
	return dash_total() if _dash_mode else 0

# How many games a Dash could list from here, open or not: the connected games
# not bashed and not rifts.
func dash_total() -> int:
	return _sorted_neighbors().filter(func(gid): return not RunGraph.is_rift_game(StringName(gid))
		).size()

func _sorted_neighbors() -> Array:
	var nbrs: Array = []
	for gid in RunGraph.neighbors(GameState.current_game_id):
		if not GameLoop2.is_bashed(gid):
			nbrs.append(gid)
	var seed_key := _offer_seed()
	nbrs.sort_custom(func(a, b): return hash(seed_key + String(a)) < hash(seed_key + String(b)))
	return nbrs

# A-Z by the name printed on the card, case- and number-aware ("Spelunky 2" after
# "Spelunky", not between "Spelunky 10" and "Spelunky"). Falls back to the id for
# a game the catalogue has lost, so the sort can never crash the offering.
func _by_display_name(a, b) -> bool:
	return _display_name_of(a).naturalnocasecmp_to(_display_name_of(b)) < 0

func _display_name_of(id) -> String:
	var game: GameData = GameLoop2.game_at(StringName(id))
	if game == null:
		game = Data.get_game(StringName(id))
	return game.display_name if game != null else String(id)

# The game that would slide into the offering if `bashed_slot` were destroyed: the
# next connected, un-bashed game that isn't already on one of the other cards. &""
# when this node's connections are exhausted — the offering just loses the card.
func _backfill_id_for(bashed_slot: StringName) -> StringName:
	var offered: Dictionary = {}
	for c in _choices:
		offered[StringName(c["slot"])] = true
	for gid in _sorted_neighbors():
		if gid == bashed_slot or offered.has(gid):
			continue
		return gid
	return &""

# What the offering draw is keyed on. Stable for as long as the player stands
# where they are — bashing or transmuting one card must not reshuffle the others —
# and changed by exactly two things: a Scramble (_scramble_salt), and ARRIVING
# here again (_visits). The visit count is what makes a REVISIT a fresh decision:
# the same node hands you a different subset of its neighbours the second time
# through. (At a node with no more neighbours than the cap the slots can't change,
# so the reroll lands on the goal-enemies behind them, which are rolled fresh on
# every _build_choices anyway.)
func _offer_seed() -> String:
	var cur: StringName = GameState.current_game_id
	return "%s|%d|%d|" % [String(cur), _scramble_salt, int(_visits.get(cur, 0))]

func _build_choices() -> void:
	# AN AIM DOES NOT SURVIVE THE TABLE IT WAS TAKEN ON. Every path that redraws the
	# offering comes through here — a scramble, a pick, a report, a bash refilling a
	# slot — and an armed Bash still up afterwards would be pointed at whatever card
	# happened to land in that position, which is not the card the player was aiming
	# at. Nothing has been spent, so this costs them only the second press.
	_armed_verb = &""
	_choices.clear()
	# The distances the route badges quote are re-read with the offering rather
	# than cached for the run — the amulet and the game filter both outlive a
	# single draw, and neither is this screen's to assume.
	_rebuild_amulet_distances()
	var tier: int = _current_tier()
	# The enemy behind a slot is remembered for as long as the offering itself
	# stands, so re-drawing the cards (a bash refilling a slot, a transmute swapping
	# one) leaves the OTHER cards' enemies exactly as they were. Moving, scrambling
	# or crossing a difficulty gate is what re-rolls them.
	# THE BOSS IS NO LONGER PART OF THIS KEY, because a boss is no longer a card
	# (§19.6). It used to read `_boss_round`, so crossing the every-third-GAME
	# capstone re-rolled every slot's enemy into a boss; the capstone is every
	# third SPAWN EVENT now and lands on the board rather than on the offering.
	var enemy_key: String = "%s|%d" % [_offer_seed(), tier]
	if enemy_key != _slot_enemy_key:
		_slot_enemies.clear()
		_slot_enemy_key = enemy_key
	var amulet: StringName = GameState.goal_game_id()
	for gid in _offered_ids():
		var game: GameData = GameLoop2.game_at(gid)
		if game == null:
			continue
		var type_key: StringName = GameLoop2.game_type_key(game)
		var slot_key: String = "%s>%s" % [String(gid), String(game.id)]
		var enemy: GoalEnemyData = _slot_enemies.get(slot_key)
		if enemy == null:
			enemy = _roll_card_enemy(gid, type_key, tier)
			_slot_enemies[slot_key] = enemy
		_choices.append({
			"game": game, "enemy": enemy, "slot": gid,
			# `boss` stays on the record and is always false now: the Amulet
			# stands a boss (§19.10) and the capstone spawns one, but neither is the
			# card's advertised enemy. Kept because the card, the modal and the
			# checklist all read it, and a key that vanishes reads as a bug rather
			# than as a rule.
			"boss": false, "amulet": gid == amulet,
			# Judged on the GAME, not the slot: a transmuted card plays the
			# replacement game, so that's the clear the Dash bonus keys off.
			"repeat": GameState.has_played_game(game.id),
		})
	_add_rift_key_cards(tier)
	_add_location_rift_cards(tier)

# Where a Rift Key may lead from here: a game two hops away that is ALSO two hops
# nearer the Amulet (home, when carrying it). The rift game is a hop of its own,
# so a key that led anywhere else two hops out spent a game for no ground or for
# ground lost — the owner, 28 Oct 2026: "it feels like a bad decision cuz it makes
# the path so much longer". Now it is never worse than the best ordinary step: a
# game to the rift and a game to its far end, two hops nearer for two games.
# No such game (beside the Amulet, or off its route) means no key cards.
func rift_key_dests() -> Array:
	var here: StringName = GameState.current_game_id
	var d_here: int = steps_to_amulet(here)
	return RunGraph.rift_key_destinations(here).filter(func(gid):
		var d: int = steps_to_amulet(StringName(gid))
		return not GameLoop2.is_bashed(StringName(gid)) \
			and d_here >= 2 and d >= 0 and d == d_here - 2)

# RIFT KEY CARDS (docs/rifts-design.md §8). While the player holds a key, every
# slot the offering leaves empty — a game with fewer connections than cards — is
# filled with a rift card: a specific rift game, and the game exactly two away on
# a neighbouring branch its rift would lead to — two hops NEARER the Amulet
# (`rift_key_dests`). Picking one spends a key
# (`_open_rift_key`). Seeded off the offering, so redrawing the table keeps them
# and a Scramble deals new ones, game and destination both.
func _add_rift_key_cards(tier: int) -> void:
	_key_cards.clear()
	_dealt_with_keys = GameState.keys > 0
	if _dash_mode or _asking_return() or GameState.keys <= 0 or not Settings.rifts_enabled:
		return
	var empty: int = offer_count() - _choices.size()
	if empty <= 0:
		return
	var dests: Array = rift_key_dests()
	if dests.is_empty():
		return
	var seed_key: String = _offer_seed()
	if seed_key != _key_skip_seed:
		_key_skip.clear()
		_key_skip_seed = seed_key
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed_key + "rift-key")
	for i in range(dests.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var t = dests[i]
		dests[i] = dests[j]
		dests[j] = t
	var exclude: Dictionary = _key_skip.duplicate()
	for gid in GameLoop2.bashed:
		exclude[StringName(gid)] = true
	for c in _choices:
		exclude[StringName(c["slot"])] = true
		exclude[(c["game"] as GameData).id] = true
	# A GAME A KEY CARD HAS ALREADY LED TO AT ANOTHER TABLE IS NOT DEALT AGAIN this
	# run (GameState.key_rift_dealt). The rotation sorts the least-used rift game
	# first, so without this the same game headed every keyed table. When the pool
	# runs dry the repeats come back rather than leaving the slots empty.
	var seen_elsewhere: Dictionary = {}
	for gid in GameState.key_rift_dealt:
		if String(GameState.key_rift_dealt[gid]) != seed_key:
			seen_elsewhere[StringName(gid)] = true
	var with_seen: Dictionary = exclude.duplicate()
	with_seen.merge(seen_elsewhere)
	var games: Array = RunGraph.rift_key_games(rng, with_seen)
	if games.size() < empty:
		for gid in RunGraph.rift_key_games(rng, exclude):
			if not games.has(gid):
				games.append(gid)
	for i in range(mini(empty, games.size())):
		var gid := StringName(games[i])
		var game: GameData = Data.get_game(gid)
		if game == null:
			continue
		var dest := StringName(dests[i % dests.size()])
		var slot_key: String = "%s>%s>key" % [String(gid), String(dest)]
		var enemy: GoalEnemyData = _slot_enemies.get(slot_key)
		if enemy == null:
			enemy = GameLoop2.roll_enemy(GameLoop2.game_type_key(game), tier)
			_slot_enemies[slot_key] = enemy
		_key_cards[gid] = dest
		if not GameState.key_rift_dealt.has(String(gid)):
			GameState.key_rift_dealt[String(gid)] = seed_key
		_choices.append({
			"game": game, "enemy": enemy, "slot": gid,
			"boss": false, "amulet": false,
			"repeat": GameState.has_played_game(gid),
			"rift_key": dest,
		})

# --- the location (docs/locations-design.md §6) ------------------------------
#
# A location is DEALT by the loop (the run's start, a difficulty up) and SHOWN by
# the page WITHOUT TAKING THE SCREEN (the owner, 22 Nov 2026): nothing pops up
# over the run. The run's first location is previewed on the entrance screen
# (StartPicker). A difficulty up's is a CARD TOAST — its art and the new tier
# (`_announce_difficulty_step`) — and its chip on the DIFFICULTY strip glows until
# it is clicked (`GameLoop2.location_unseen`, saved), which opens the popup.

const LOCATION_POPUP := "res://scripts/redesign2/LocationPopup.gd"
var _location_popup: Control = null

func _on_location_changed(_id: StringName) -> void:
	if _board != null:
		_board.refresh()

# Open the location's popup — the chip's click (nothing opens it by itself any
# more). Public for the chip, the tests and the driver. Null with no location.
func show_location(arrival: bool = false) -> Control:
	var loc: LocationData = Locations.current()
	if loc == null:
		return null
	if _location_popup != null and is_instance_valid(_location_popup):
		_location_popup.close()
	GameLoop2.location_unseen = false
	# The chip stops glowing the moment it is opened, not when the window shuts.
	if _board != null:
		_board.refresh()
	_location_popup = load(LOCATION_POPUP).new()
	_location_popup.setup(self, loc, arrival)
	_location_popup.finished.connect(func():
		_location_popup = null
		_refresh()
		autosave())
	return _location_popup

# THE VOID'S RIFT (docs/locations-design.md §3): while the location says
# `offering_rift`, that many cards of every offering are a rift card — the same
# card a Rift Key deals (§8 of the rifts doc: a rift game, and the game two away
# it leads on to), except that it is FREE: taking it spends no key.
#
# It TAKES THE PLACE of an ordinary card rather than waiting for an empty slot,
# because the location's promise is "one of the games on offer is a rift", not
# "a rift if there is room". Two cards are never the one replaced: the Amulet, and
# the last card left on a shortest road to it — a rift may never shorten anything
# (rifts doc §2), and it must not quietly lengthen the road either. With nothing
# safe to replace it is added past the end instead.
func _add_location_rift_cards(tier: int) -> void:
	var want: int = Locations.offering_rifts()
	if want <= 0 or _dash_mode or _asking_return() or not Settings.rifts_enabled:
		return
	var dests: Array = RunGraph.rift_key_destinations(GameState.current_game_id).filter(
		func(gid): return not GameLoop2.is_bashed(StringName(gid)))
	if dests.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(_offer_seed() + "location-rift")
	var exclude: Dictionary = _key_skip.duplicate()
	for gid in GameLoop2.bashed:
		exclude[StringName(gid)] = true
	for c in _choices:
		exclude[StringName(c["slot"])] = true
		exclude[(c["game"] as GameData).id] = true
	var games: Array = RunGraph.rift_key_games(rng, exclude)
	var here: int = steps_to_amulet(GameState.current_game_id)
	for i in range(mini(want, games.size())):
		var gid := StringName(games[i])
		var game: GameData = Data.get_game(gid)
		if game == null:
			continue
		var dest := StringName(dests[rng.randi() % dests.size()])
		var slot_key: String = "%s>%s>void" % [String(gid), String(dest)]
		var enemy: GoalEnemyData = _slot_enemies.get(slot_key)
		if enemy == null:
			enemy = GameLoop2.roll_enemy(GameLoop2.game_type_key(game), tier)
			_slot_enemies[slot_key] = enemy
		var card := {
			"game": game, "enemy": enemy, "slot": gid,
			"boss": false, "amulet": false,
			"repeat": GameState.has_played_game(gid),
			"rift_key": dest, "free_rift": true,
		}
		_key_cards[gid] = dest
		# Which ordinary card makes room: not the Amulet, not a rift, and not the
		# last one standing on a shortest road.
		var optimal: Array = []
		var ordinary: Array = []
		for j in range(_choices.size()):
			var c: Dictionary = _choices[j]
			if bool(c.get("amulet", false)) or c.has("rift_key"):
				continue
			ordinary.append(j)
			var there: int = steps_to_amulet(StringName(c["slot"]))
			if here >= 0 and there >= 0 and there < here:
				optimal.append(j)
		var replaceable: Array = ordinary.filter(
			func(j): return optimal.size() > 1 or not optimal.has(j))
		if replaceable.is_empty():
			_choices.append(card)
		else:
			_choices[int(replaceable[rng.randi() % replaceable.size()])] = card

# OPEN THE RIFT a key card promised (docs/rifts-design.md §8): spend the key and
# lay the rift ONE-ENDED, off its destination only. The way back to where it was
# opened from is never laid, so it is a one-way passage, and a game hanging off
# one end can never shorten anything. The commit that follows stands rift bodies
# on it, as on every rift (§6).
func _open_rift_key(choice: Dictionary) -> void:
	var gid := StringName(choice["slot"])
	var dest := StringName(choice["rift_key"])
	# The Void's card is free (docs/locations-design.md §3): no key is spent.
	if not bool(choice.get("free_rift", false)):
		GameState.keys = maxi(0, GameState.keys - 1)
	var laid: Array = GameState.rifts.duplicate(true)
	laid.append({"game": String(gid), "a": String(dest), "b": "", "kind": RunGraph.RIFT_KEYED})
	GameState.set_rifts(laid)
	GameStats.record_key_rift(gid)
	_key_cards.clear()
	var game: GameData = Data.get_game(gid)
	var there: GameData = Data.get_game(dest)
	GameLog.add("🗝 A key turns, and a rift opens onto %s. It leads one way: on to %s." % [
		game.display_name if game != null else String(gid),
		there.display_name if there != null else String(dest)], UITheme.RIFT)

# --- rendering ------------------------------------------------------------

# ONCE A FRAME, AND THE FIRST ONE AT ONCE — for the repaints a STATE SIGNAL asks
# for. Health, Max Health, the stats and the purse each have a signal, and one act
# can fire them hundreds of times in a frame: a coin payout fires every Dragon
# Fruit owned, each one moves Max Health twice and recomputes the stats, and a pack
# holding Padding relists itself on every coin. The play bot caught 1,000 of each
# in one frame and 100,000 new nodes with them (4 Dec 2026) — the same overflow of
# Godot's message queue the board and the pack were gated against. So the first
# signal in a frame repaints straight away, as it always did, and any more in that
# frame are answered by ONE repaint at its end. A direct call (`_refresh_stats()`
# from the page's own code) is never held: only the signal handlers come through
# here, keyed by what they repaint so two of them never cancel each other.
var _gate_frame: Dictionary = {}   # key -> the frame it last painted in
var _gate_owed: Dictionary = {}    # key -> the repaint owed at the frame's end

func _once_a_frame(key: StringName, paint: Callable) -> void:
	var frame: int = Engine.get_process_frames()
	if int(_gate_frame.get(key, -1)) == frame:
		if not _gate_owed.has(key):
			_gate_owed[key] = paint
			_settle_gate.call_deferred(key)
		return
	_gate_frame[key] = frame
	paint.call()

func _settle_gate(key: StringName) -> void:
	var paint = _gate_owed.get(key)
	_gate_owed.erase(key)
	if paint is Callable and (paint as Callable).is_valid() and is_inside_tree():
		(paint as Callable).call()

func _on_vitals_changed(_hp: int = 0, _max_hp: int = 0) -> void:
	_once_a_frame(&"stats", _refresh_stats)

func _on_stats_changed(_a = null) -> void:
	_once_a_frame(&"stats", _refresh_stats)

# A pickup changed the pack — so repaint EVERYTHING, not just the pack and the
# chip row.
#
# An item's payload lands on the run the instant it is picked up: passive
# stat_bonuses are folded in, item_acquired effects have already fired, a shield
# grant is already spendable, and a Mine-r Construction has already grown the
# board (GameLoop2.sync_grid_bounds hangs off this same signal). This used to
# relist the pack and repaint the chips only, which left the shield pips and the
# board itself quoting numbers from before the pickup until the next report came
# along to refresh them.
#
# AT MOST ONE REPAINT A FRAME, AND THE FIRST ONE AT ONCE. The board's repaint
# builds the whole grid again (~1,600 nodes on a crowded board), and a single
# act can change the pack hundreds of times in one frame — a pack that big, a
# chest that full, a passive that touches every piece. Each one repainted, and
# the play bot's crash (4 Dec 2026) was 252 of them in one frame: ~400,000
# controls queued their layout, Godot's message queue ran out and the game
# segfaulted. Now the first change in a frame repaints straight away, as it
# always did, so what was just done shows at once; any more in that frame are
# folded into one repaint at its end (`_flush_pack_repaint`).
var _pack_painted_frame: int = -1
var _pack_repaint_owed: bool = false

func _on_inventory_changed() -> void:
	if _board == null:
		return
	var frame: int = Engine.get_process_frames()
	if frame == _pack_painted_frame:
		if not _pack_repaint_owed:
			_pack_repaint_owed = true
			_flush_pack_repaint.call_deferred()
		return
	_pack_painted_frame = frame
	_repaint_for_pack()

func _flush_pack_repaint() -> void:
	if not _pack_repaint_owed:
		return
	_pack_repaint_owed = false
	if is_inside_tree() and _board != null and is_instance_valid(_board):
		_repaint_for_pack()

func _repaint_for_pack() -> void:
	_refresh_items()
	_refresh_stats()
	_refresh_attempts()
	_refresh_stage()
	# The board is the one thing that has to wait. A repaint frees every body on
	# it, and the resolve animation is sliding those bodies — so a pickup that
	# lands mid-playback (an enemy drop, an event's payout) would wipe the
	# animation it arrived in the middle of. Deferred to _end_resolve instead,
	# which is the moment the board is the player's again.
	if _resolving:
		_board_dirty = true
		return
	_board.refresh()

# ONE REPAINT PER TURN, NOT ONE PER STEP OF IT. GameLoop2 emits `loop_changed` at
# several points inside a single enemy turn (each body that moves, crashes, an
# admission from the queue), and each one used to repaint the whole page — about
# 40 ms apiece on a crowded board, all of it spent before the first frame of the
# turn's animation, which is the stall the owner saw when "there's a lot of
# enemies on the screen and they take their turn" (5 Nov 2026). While a turn is
# resolving the signal is noted rather than answered (_hold_loop_refresh), and the
# caller's own `_refresh()` afterwards is the one repaint; a turn whose caller
# does not repaint is caught by the deferred flush.
#
# …AND ONE REPAINT PER FRAME OUTSIDE A TURN. The hold only covers the turn. A
# Brimstone + Hot Bombs blast lays a tile on every cell of its cross and stuns
# every body the rays cross, and each of those emits `loop_changed` on its own
# (GameLoop2.bomb → _explode → apply_tile → _fire_tile_on_standing →
# apply_status_to): the play bot caught one bomb repainting the page 40 times in
# a frame, 30,000 nodes, with every new Control queueing a deferred call of its
# own — the "Message queue out of memory" crash (4 Dec 2026). So the first
# signal in a frame repaints at once, as it always did, and any more in the same
# frame are answered by ONE repaint at the end of it (_flush_loop_refresh) —
# still before the frame is drawn, so the player never sees the page behind. An
# explicit `_refresh()` (every action of this page ends in one) is not counted
# and settles what is owed, the same rule as the pack (_on_inventory_changed).
var _hold_loop_refresh: bool = false
var _loop_refresh_owed: bool = false
var _loop_painted_frame: int = -1

func _on_loop_changed() -> void:
	if _hold_loop_refresh:
		_loop_refresh_owed = true
		return
	var frame: int = Engine.get_process_frames()
	if frame == _loop_painted_frame:
		if not _loop_refresh_owed:
			_loop_refresh_owed = true
			_flush_loop_refresh.call_deferred()
		return
	_loop_painted_frame = frame
	_refresh()

# A VERB'S OWN REPAINT, when the loop has not already made it (the test bot, 10
# Dec 2026). Push, Bomb and the frozen push all end in `loop_changed`, and the
# listener above repaints the page the moment it is said; the verb then repainted
# it again, so every bomb was two full repaints. On the bot's session AY (Retro
# Bat, Fracture 5, seed 613003: 4,823 relics) a repaint is ~250 ms and a bomb was
# a 2 s frame. Skipped only when that listener painted in THIS frame and nothing
# has been owed since; held, owed or never painted, the verb repaints as it did.
func _refresh_unless_painted() -> void:
	if _loop_painted_frame == Engine.get_process_frames() and not _loop_refresh_owed \
			and not _hold_loop_refresh:
		return
	_refresh()

func _release_loop_refresh() -> void:
	_hold_loop_refresh = false
	if _loop_refresh_owed:
		_flush_loop_refresh.call_deferred()

func _flush_loop_refresh() -> void:
	# A hold that began since this was queued owns the repaint now: its release
	# flushes again.
	if _hold_loop_refresh:
		return
	if _loop_refresh_owed and is_inside_tree():
		_refresh()

func _refresh(_a = null) -> void:
	_loop_refresh_owed = false
	RankRewardQueue.settle()
	if _board == null:
		return
	# A REPAINT READS THE BOARD A DOZEN TIMES and changes none of it, so the Bolster
	# auras are worked out once for the lot (GameLoop2.hold_auras): on a board of 92
	# that is most of a quarter-second repaint.
	GameLoop2.hold_auras()
	_repaint()
	GameLoop2.release_auras()

func _repaint() -> void:
	_refresh_stats()
	_refresh_items()
	_refresh_route_strip()
	_board.refresh()
	# …which is the board repaint a burst of defeats was owed, too.
	_board_painted_frame = Engine.get_process_frames()
	_board_refresh_owed = false
	_refresh_attempts()
	_refresh_stage()
	if not GameLoop2.last_result.is_empty():
		_log.text = _result_text(GameLoop2.last_result)
	if _phase != Phase.SELECT:
		_dismiss_offer_path()
	if _phase == Phase.START_SELECT:
		# NOTHING IS DRAWN INTO THE PAGE HERE ANY MORE. The opening choice is
		# `StartPicker`, a screen of its own mounted over this one (see
		# `_open_start_picker`), and the page underneath is hidden while it is up —
		# so the heading, the start cards and the hover line this branch used to
		# fill are all somewhere else now, drawn once.
		#
		# The controls row is still emptied by hand rather than through
		# `_render_controls`, and its guard invalidated with it: a signature
		# describing a row that something else has since emptied is the one way it
		# goes stale.
		_clear(_controls_row)
		_controls_sig = ""
		_populate_standing_checklist()
	elif _phase == Phase.SELECT:
		_select_head.text = ("Stay here, or head back?"
			if _asking_return() else "Choose a Game")
		_refresh_select_head_btn()
		_fit_select_head()
		_render_controls()
		# A KEY GAINED OR SPENT WITH THE OFFERING UP (a loot pickup, an item) changes
		# whether its empty slots carry rift cards, so the table is dealt again — on
		# the transition only, since a re-deal also drops an armed verb.
		if (GameState.keys > 0) != _dealt_with_keys and not _asking_return():
			_build_choices()
		_render_choices()
		# The standing goals change with the stack (a bomb, a fulfilment, a scroll),
		# so they're rebuilt with the rest of the screen. Safe here because nothing
		# in this list is a tick box holding player input — that only exists in the
		# report step, which _refresh deliberately doesn't touch.
		_populate_standing_checklist()
	elif _phase == Phase.PLAYING:
		_now_playing.text = _now_playing_text()
		# The cover of the game you are actually playing, and nothing else: what is
		# on the board is on the board (see the row's own comment).
		var game: GameData = _chosen.get("game")
		_now_playing_cover.texture = game.cover_image if game != null else null
		# The tier badge rides the cover here as it does everywhere else, but this
		# TextureRect OUTLIVES the game it is drawing — the panel is built once and
		# re-pointed at each new cover — so the old badge has to come off before the
		# new one goes on, or a run would stack one pill per game played.
		for old_badge in _now_playing_cover.get_children():
			_now_playing_cover.remove_child(old_badge)
			old_badge.queue_free()
		if game != null:
			UITheme.attach_tier_badge(_now_playing_cover, game.id)
		# The clock wants the frame hook for as long as this game is in play, and
		# _wants_process is the one gate that decides (the loot overlay shares it). Asked here because taking a game is the moment the
		# answer changes.
		_refresh_split_panel()
		set_process(_wants_process())
		# …AND THE REPORT STEP, when the goals it lists have changed under it. A D10
		# re-rolls every non-boss body mid-game and a Create Monster conjures a new
		# one, and until now the checklist went on asking about the board as it
		# stood when the game was taken — so a player who spent a charge escaping a
		# goal was still being asked to tick it.
		#
		# GUARDED BY A SIGNATURE, not rebuilt on every repaint, which is what this
		# branch has always deliberately avoided: the panel holds tick boxes. Safe
		# because a confirmed row is remembered by GameLoop2 rather than by its box
		# (ReportChecklist._play_panel_sig spells the whole argument out), so what a
		# rebuild restores is everything that was actually answered.
		if _checklist != null and _checklist.play_panel_stale():
			_populate_play_panel()
	_fit_canvas_to_page.call_deferred()

# --- the page's own width --------------------------------------------------
#
# THE PAGE IS TWO COLUMNS AND THEY DO NOT SHRINK. The left is the offering — three
# covers side by side, or more with a game_choices bonus — and the right is the
# battlefield, which gains a column per difficulty tier. Neither is padded: both
# are as narrow as their contents allow already. So on a big board with a wide
# offering the pair is simply wider than the 1280 canvas, and what happened then
# was that the right-hand edge of the board went off the page — the scroll region
# hosting it draws no horizontal bar (SHOW_NEVER), by design, because a bar there
# is chrome rather than a fix.
#
# The fix is the other way round: the CANVAS is fitted to the page. The layout
# says how wide it needs to be, Settings widens the canvas to match, and the
# stretch draws the whole thing a little smaller inside the same window. Nothing
# is cropped and nothing has to be redesigned for the largest board it will ever
# have to hold.
#
# Deferred and measured off the ROOT's combined minimum size, because that is the
# one number that already accounts for every column, gutter and margin on the
# page — and it is only correct once Godot has laid the frame out, which is why
# every caller comes through call_deferred.
func _fit_canvas_to_page() -> void:
	if _scroll == null or not is_instance_valid(_scroll) or not is_inside_tree():
		return
	var root: Control = _scroll.get_child(0) as Control if _scroll.get_child_count() > 0 else null
	if root == null:
		return
	# The scroll's own left/right offsets are outside the content and have to be
	# paid for too, or the page fits by exactly the width of its margins.
	#
	# The HEADER is measured alongside it rather than through it: it used to be the
	# first row of `root` and so was already inside this number, and it is now on a
	# layer of its own (_mount_header). Left out, a long road-walked strip would
	# push the title and the menu off the right edge of a canvas that had been
	# fitted to the columns underneath and nothing else.
	var page_w: float = root.get_combined_minimum_size().x
	var needed: float = page_w
	if _header_bar != null and is_instance_valid(_header_bar):
		needed = maxf(needed, _header_bar.get_combined_minimum_size().x)
	Settings.request_canvas_width(int(ceil(needed + 32.0)))
	# The page's own overflow only: a header too long for the widest canvas is
	# not the board's to make room for, since it is on a layer of its own. The
	# header makes its own room, out of the road strip.
	_fit_board_across(page_w + 32.0 - float(Settings.CANVAS_MAX_WIDTH))
	_fit_strip_to_header()

# THE ROAD STRIP GIVES THE HEADER ITS ROOM BACK (see _strip_stops). Over the
# widest canvas, it drops as many of its oldest stops as the overflow is wide;
# with a whole stop's room to spare, it takes one back, up to STRIP_MAX_STOPS.
# Each move is a whole stop and a stop only comes back when it still fits after,
# so the two can never chase each other.
func _fit_strip_to_header() -> void:
	if _header_bar == null or not is_instance_valid(_header_bar) or _route_strip == null:
		return
	var header_w: float = _header_bar.get_combined_minimum_size().x + 32.0
	var over: float = header_w - float(Settings.CANVAS_MAX_WIDTH)
	var stop_w: float = STRIP_COVER.x + STRIP_ARROW
	var want: int = _strip_stops
	if over > 0.0:
		want = maxi(1, _strip_stops - int(ceil(over / stop_w)))
	elif over + stop_w <= 0.0:
		want = mini(STRIP_MAX_STOPS, _strip_stops + 1)
	if want == _strip_stops:
		return
	_strip_stops = want
	_refresh_route_strip()
	_fit_canvas_to_page.call_deferred()

# THE BOARD GIVES UP WHAT THE WIDEST CANVAS CANNOT HOLD (BattlefieldView's width
# cap). The canvas widens for the page up to Settings.CANVAS_MAX_WIDTH, and past
# that the page ran off the right of the window: only a board grown by a pile of
# copied Mine-R Constructions gets there. The cap is lifted whenever the grid
# changes size and measured again, and otherwise only tightens, the way the
# height cap does (_fit_board_to_room).
var _board_across_sig: String = ""

# THE LEFT COLUMN'S FLOOR. It had none: it was as narrow as its contents allowed,
# and "✓ Completed Game" clips its text (so the two halves of its row stay equal),
# which left the column's minimum to the covers. On a board grown past the window
# the board took everything else: VH photographed "✓ Comple" and a checklist a
# word a line in a 300px column (10 Dec 2026). A board fitted to its budget
# (BattlefieldView.FIELD_WIDTH_BUDGET) leaves the column ~595px at 1280, so the
# floor is only met once relics have grown the board past ~10 columns, and the
# board's width cap pays for it there.
const LEFT_FLOOR := 420

func _fit_board_across(over: float) -> void:
	if _board == null or not is_instance_valid(_board):
		return
	var sig: String = "%d|%d" % [GameLoop2.grid_cols(), GameLoop2.grid_rows()]
	if sig != _board_across_sig:
		_board_across_sig = sig
		if BattlefieldView.set_width_cap(-1):
			_board.refit()
			_fit_canvas_to_page.call_deferred()
			return
	# Nothing to give, or nothing left to give it with: at CELL_FLOOR the cells
	# have stopped shrinking, and tightening the cap again would only refit the
	# same board every frame.
	if over <= 0.0 or _board.cell_edge() <= BattlefieldView.CELL_FLOOR:
		return
	var cap: int = int(floor(_board.grid_width() - over))
	var current: int = BattlefieldView.width_cap()
	if current >= 0:
		cap = mini(cap, current)
	if BattlefieldView.set_width_cap(maxi(cap, 0)):
		_board.refit()
		_fit_canvas_to_page.call_deferred()

# --- the road walked, across the top of the page ---------------------------
#
# The end-of-run screen has always drawn the run as a line of covers with arrows
# between them, and it is the clearest picture of a run this project has. It only
# ever appeared once the run was over. This is the same picture, live, in the
# header — games PLAYED only, oldest first, ending on the one underfoot.
#
# It has to share one 1280-wide row with the health chip, the gold chip, the
# title and the menu, and the page underneath it must still fit 720 without
# scrolling — so the covers are SMALL (STRIP_COVER) and carry no name, with the
# name on the hover instead. That is the trade the header can afford: the strip's
# job here is the SHAPE of the run, not a readable list of it, and the names are a
# tooltip away for anyone who wants them.
const STRIP_COVER := Vector2(34, 45)
const STRIP_ARROW := 15.0
# Past this many stops the oldest ones are dropped and an ellipsis stands in for
# them. A run of eight games fits comfortably; a run that has doubled back over a
# hub a dozen times does not, and the recent end of the road is the half worth
# keeping.
const STRIP_MAX_STOPS := 12
# …and FEWER when the header cannot hold twelve even on the widest canvas: the
# stat chips grow with their numbers, and the test bot's session VG (level 106,
# 1418/1478 Health, 227 Shields) had a header 1,859px wide on a canvas that stops
# at 1,760, with the Menu button pushed off the right edge (10 Dec 2026). The
# strip clips what it draws, but an HBox still asks for every cover's width, so
# clipping alone never gave the room back. `_fit_strip_to_header` sets this.
var _strip_stops: int = STRIP_MAX_STOPS

func _refresh_route_strip() -> void:
	if _route_strip == null:
		return
	_clear(_route_strip)
	# Nothing to draw before the run has a position. The strip stays MOUNTED and
	# expanding even when it is empty, rather than hiding: it is the header's
	# spacer as well as its picture, and a hidden Control takes no room — which is
	# what used to let the title and the menu slide to the LEFT of the header on
	# the start picker and jump to the right the moment the first game was taken.
	if _phase == Phase.START_SELECT or GameState.current_game_id == &"":
		return

	# GAMES PLAYED, and only games played — the Amulet is back at the strip's far
	# end since 20 Nov 2026, but as its own gold tile past a gap that says how
	# far it is, never as a stop on the road. The strip used to close on the AMULET,
	# with the gap not yet walked drawn dashed — which meant the header carried a
	# cover for a game the player had never been to, sitting right beside the ones
	# they had, reading as "and then you went here". The road ahead has two screens
	# of its own (the 🗺 map and the route ladder); this one is the road BEHIND.
	#
	# Repeats included (GameState.walked_path): going back to a game is a real stop
	# on the road and the strip is the only place that says the run doubled back.
	var stops: Array = GameState.walked_path()
	# Index for index with `stops`, and sliced with it below so the two stay
	# aligned — a road drawn with the wrong outcomes is worse than one drawn with
	# none, because it makes a claim.
	var won: Array = GameState.walked_outcomes()

	var trimmed: bool = stops.size() > _strip_stops
	if trimmed:
		var cut: int = stops.size() - _strip_stops
		stops = stops.slice(cut)
		won = won.slice(cut) if won.size() > cut else []
	if trimmed:
		var more := Label.new()
		more.text = "…"
		more.tooltip_text = "Earlier games are off the end of the strip — the full road is on the 🗺 map."
		more.custom_minimum_size = Vector2(16, STRIP_COVER.y)
		more.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		more.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
		_route_strip.add_child(more)

	# `here` is the LAST stop, not every stop that happens to be this game: a run
	# that came back to a hub has that hub on the strip twice and only one of them
	# is where the player is standing.
	var last: int = stops.size() - 1
	for i in range(stops.size()):
		_route_strip.add_child(
			_strip_stop(stops[i], i == last, bool(won[i]) if i < won.size() else false))
		if i < last:
			_route_strip.add_child(_strip_arrow())

	# The strip takes the room the title and the chips leave and no more; anything
	# past that is clipped rather than allowed to push the menu button off the page.
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_route_strip.add_child(spacer)

	# THE AMULET, AT THE FAR END (the owner, 20 Nov 2026: "all the way to the right
	# of that be the amulet game"). Kept apart from the road by the spacer and by
	# how many steps away it is, and ringed gold with a 🏆, so it never reads as a
	# stop the run has made — which is why it was once taken off the strip.
	var amulet: StringName = GameState.goal_game_id()
	if amulet != &"" and amulet != GameState.current_game_id:
		var steps: int = steps_to_amulet(GameState.current_game_id)
		var gap := Label.new()
		gap.name = "AmuletSteps"
		gap.text = ("· · %s · ·" % Plural.count(steps, "step")) if steps > 0 else "· · ·"
		gap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		gap.custom_minimum_size.y = STRIP_COVER.y
		gap.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		gap.add_theme_color_override("font_color", UITheme.GOLD.lerp(UITheme.TEXT_FAINT, 0.4))
		_route_strip.add_child(gap)
		_route_strip.add_child(_strip_amulet(amulet, steps))

# One cover on the strip. `is_here` rings the game you are standing on; every
# other stop is a plain frame. The Amulet has its own tile at the far end of the
# strip (_strip_amulet), set apart so it never reads as a stop.
func _strip_stop(id: StringName, is_here: bool, beaten: bool = false) -> Control:
	var game: GameData = GameLoop2.game_at(id)
	if game == null:
		game = Data.get_game(id)
	# THE ROAD SAYS HOW EACH STOP WENT. Green for a game beaten on that visit,
	# ORANGE for one the run walked away from — a missed goal, an escape (§3.2),
	# or a teleport that passed through without playing at all. They are one
	# colour because they are one fact: you were there and the game is still
	# standing. The game under your feet keeps the accent ring instead; it has not
	# gone either way yet.
	var border: Color = UITheme.ACCENT if is_here \
		else (UITheme.SUCCESS if beaten else UITheme.UNBEATEN)
	var width: int = 2 if is_here else 1
	var frame := HoverPanel.new()
	frame.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.BG_DEEP, 3, 1, width, border))
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.set_meta("stop", id)
	var name_text: String = game.display_name if game != null else String(id)
	if is_here:
		frame.tooltip_text = "▶ %s — you are here" % name_text
	else:
		frame.tooltip_text = "%s — %s" % [name_text,
			"beaten" if beaten else "walked away from"]
	# HOVER FOR ITS PROFILE (the owner, 20 Nov 2026), the map's game card, headed
	# with what this stop was.
	if game != null:
		HoverCard.profile(frame, game.id, "▶ You are here" if is_here
			else ("Beaten on this visit" if beaten else "Walked away from"), border)

	if game != null and game.cover_image != null:
		var art := TextureRect.new()
		art.texture = game.cover_image
		art.custom_minimum_size = STRIP_COVER
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(art)
	else:
		var blank := Label.new()
		blank.custom_minimum_size = STRIP_COVER
		blank.text = name_text.substr(0, 2)
		blank.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		blank.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		blank.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		blank.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		frame.add_child(blank)
	return frame

# The Amulet's tile: the same small cover, ringed gold, with a 🏆 on its corner.
# Its hover is its profile, headed with how far it is.
func _strip_amulet(id: StringName, steps: int) -> Control:
	var frame: Control = _strip_stop(id, false)
	frame.remove_meta("stop")
	frame.set_meta("amulet", id)
	frame.name = "AmuletTile"
	frame.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.BG_DEEP, 3, 1, 2, UITheme.GOLD))
	var game: GameData = Data.get_game(id)
	var name_text: String = game.display_name if game != null else String(id)
	frame.tooltip_text = "🏆 %s — %s" % [name_text, GameState.goal_word()]
	HoverCard.profile(frame, id, "🏆 %s — %s" % [GameState.goal_word().capitalize(),
		Plural.count(steps, "step") + " away" if steps > 0 else "the goal"], UITheme.GOLD)
	var cup := Label.new()
	cup.text = "🏆"
	cup.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	cup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cup.size_flags_horizontal = Control.SIZE_SHRINK_END
	cup.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.add_child(cup)
	return frame

# The Amulet tile at the strip's end, or null before the run has one.
func route_strip_amulet() -> Control:
	if _route_strip == null:
		return null
	return _route_strip.get_node_or_null("AmuletTile")

func _strip_arrow() -> Control:
	var a := ROUTE_ARROW.new()
	a.custom_minimum_size = Vector2(STRIP_ARROW, STRIP_COVER.y)
	a.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return a

# The stops the strip is showing right now, oldest first. Public so a test can
# check the picture against the run without reading TextureRects.
func route_strip_stops() -> Array:
	var out: Array = []
	if _route_strip == null:
		return out
	for c in _route_strip.get_children():
		if c is PanelContainer and c.has_meta("stop"):
			out.append(c.get_meta("stop"))
	return out

# Put the page back at the top. Both phase changes want it: picking a game lands
# you on the board, reporting lands you back on the offering.
func _scroll_to_top() -> void:
	if _scroll != null:
		_scroll.set_deferred("scroll_vertical", 0)

# The stage is the same shape in both phases — checklist left, board (and the pack
# under it) right — because both halves matter whether or not a game is in play.
# What changes is the checklist's CONTENT: while you're choosing it lists the goals
# already on you (§ _populate_standing_checklist), and while you're playing it
# becomes the report step for the game in hand. The offering sits above the pair
# and disappears once you've committed.
func _refresh_stage() -> void:
	if _stage_panel == null:
		return
	# The offering box hosts the choose-your-start cards too, so it's up in both
	# choosing phases; the scrolls panel isn't — there's nothing to read before the
	# run has a position.
	#
	# IT WAITS FOR THE HAUL. The offering used to come back the instant a game was
	# reported — `report` sets Phase.SELECT and rebuilds the cards before the board
	# has played a frame of the resolve — so the next table of games was dealt, in
	# full, in front of a player who had not yet been shown what the last game paid.
	# Then the haul screen dropped over the top of it. The offering read as a screen
	# that flashed up and was snatched away, and the haul read as an interruption to
	# a choice the player had already started making.
	#
	# So the two are put back in the order they happen in: the report, then what it
	# paid, THEN the next table. `_post_snapshot` is the report on its way to the
	# haul screen and is empty at every other moment (see its declaration), and
	# `_post_screen` is that screen while it is up — between them they cover the
	# whole wait, from the report landing to the player walking off the haul, and
	# `_on_post_game_finished` repaints to bring the cards in.
	#
	# The BOARD is not part of this and still plays out under everything: the
	# resolve is the one place the run's consequences are shown (_hold_for_resolve).
	var haul_owed: bool = not _post_snapshot.is_empty() \
		or (_post_screen != null and is_instance_valid(_post_screen))
	var choosing: bool = (_phase == Phase.SELECT or _phase == Phase.START_SELECT) \
		and not haul_owed
	_select_box.visible = choosing
	# The offering's frame goes with it, or an empty bordered box sits above the
	# checklist between games.
	var select_wrap = _select_box.get_meta("wrap", null)
	if select_wrap is Control:
		(select_wrap as Control).visible = choosing
	_play_panel.visible = _phase != Phase.OVER or _resolving
	_report_panel.visible = _phase != Phase.OVER or _resolving
	# The report-only parts of the panel: without a game in hand there is nothing to
	# launch, retry or complete.
	var playing: bool = _phase == Phase.PLAYING
	_np_box.visible = playing
	_attempt_wrap.visible = playing
	_done_btn.visible = playing

# The row above the offering. Dash and Scramble used to keep their buttons here
# AND their counts on the HUD; they are one chip apiece on the stat row under the
# offering now (_refresh_select_stats), so the only thing left to say up here is
# that a Dash is currently open — that's a MODE the offering is in, and it has to
# be stated where the cards it changes are.
func _render_controls() -> void:
	# Three inputs, and the row is empty for most of a run — so the guard is on the
	# signature alone rather than on the signature plus a child count, since "no
	# children" is a legitimate thing for it to have last drawn.
	var sig: String = "%s|%s|%s" % [str(_asking_return()), str(_dash_mode),
		String(_armed_verb)]
	# The Dash bar is rebuilt on the TRANSITION and only on it — a dozen paths drop
	# out of dash mode and none of them should have to remember to tear it down.
	# DashFilterBar.sync_to_mode is where that comparison lives.
	_dash.sync_to_mode(_dash_mode)
	if sig == _controls_sig:
		return
	_controls_sig = sig
	_clear(_controls_row)
	if _asking_return():
		var note := Label.new()
		note.text = "The detour is over — pick where the run carries on from."
		note.add_theme_color_override("font_color", UITheme.ACCENT)
		_controls_row.add_child(note)
		return
	if _dash_mode:
		var hint := Label.new()
		hint.text = "⚡ Dash — pick ANY connected game:"
		hint.add_theme_color_override("font_color", DASH_BLUE)
		_controls_row.add_child(hint)
		_controls_row.add_child(_mini_button("Cancel", cancel_dash))
	# An armed Bash or Transmute is a MODE the offering is in, exactly as a Dash is,
	# and it says so in the same place for the same reason: the cards below have
	# stopped opening when clicked, and that has to be stated where the cards are.
	if _armed_verb != &"":
		var bashing: bool = _armed_verb == &"bash"
		var armed_hint := Label.new()
		armed_hint.text = ("⛏ Bash — click the game you want destroyed:" if bashing
			else "⚗ Transmute — click the game you want swapped:")
		armed_hint.add_theme_color_override("font_color",
			BASH_ORANGE if bashing else UITheme.ACCENT)
		_controls_row.add_child(armed_hint)
		_controls_row.add_child(_mini_button("Cancel", cancel_verb))
	# ★ Rate is not on this row any more: it lives on the card a game opens
	# (GameChoiceModal._rate_button), scoring the game on that card, and on the
	# haul screen for the game that just ended.

# --- the Dash panel's search / filter / sort bar ------------------------------
#
# THE BAR IS `DashFilterBar` (docs/performance-backlog.md §1). What is left here
# is the two entry points the page and the tests call, each passing the Dash
# phase IN rather than letting the class read `_dash_mode` back out.
#
# There were three until the dead-code scan (same doc) was re-run after the split
# and found `_refresh_dash_count` with both its callers gone into the class and no
# test reaching for it — which is the fourth time that scan has caught a forward a
# refactor had just orphaned. Run it after a split, not before.

func _rebuild_dash_bar() -> void:
	_dash.rebuild(_dash_mode)

# A control on the bar moved: redraw the CARDS and leave the bar alone, so the
# search box keeps the focus and the caret the player is typing at. No caller left
# in the page — the bar's own widgets call straight through to the class — but
# `test_overworld2.gd` drives the panel with it after setting a filter by hand.
func _apply_dash_filter() -> void:
	_dash.apply(_dash_mode)


# --- the offering ------------------------------------------------------------
#
# The cards you choose your next game from, in both choosing phases, and the
# hover line under them, all live in OfferingCards. The page owns the three
# containers it fills (_choices_row, _preview, _preview_art) and decides when
# they are redrawn; these forwards keep the names the rest of this file, and the
# tests, already call.

func _render_choices() -> void:
	# NOTHING TO CHOOSE FROM until the report's chain is done (`_after_report`):
	# neither the window nor the cards, so neither shows through behind the haul.
	if _after_report and _phase == Phase.SELECT:
		_clear(_choices_row)
		_choices_row.visible = false
		if _hover_row != null:
			_hover_row.visible = false
		_dismiss_offer_path()
		return
	if _offer_path_wanted():
		_clear(_choices_row)
		_choices_row.visible = false
		if _hover_row != null:
			_hover_row.visible = false
		_render_offer_path()
		return
	_dismiss_offer_path()
	_choices_row.visible = true
	if _hover_row != null:
		_hover_row.visible = true
	if _offering != null:
		_offering.render()

# --- the offering as the Optimal Path ------------------------------------------
#
# See `_offer_path`. Everything a card did, the Optimal Path does: a row's cover
# (or a box's card on the map) opens the same GameChoiceModal (`open_choice`),
# Travel is the same `pick`, an armed Bash or Transmute is aimed at a row as it
# was at a card, a Dash lists the whole neighbourhood as rows, and what the
# card's badges said (the Amulet, a shop, a rift, a repeat's Dash, a Rift Key's
# roads) is a line on its row (`_offer_flag`).

# The offering is up as games to choose between (not the stay-or-return pair),
# and there is at least one.
func _offer_path_wanted() -> bool:
	return _phase == Phase.SELECT and not _after_report and not _asking_return() \
		and not _choices.is_empty() and GameState.goal_game_id() != &""

# Whether the Optimal Path window is up over the page right now. An armed verb
# shows it even after a Hide: the verb's targets are its rows.
func offer_path_shown() -> bool:
	return _offer_path_wanted() and (not _offer_path_hidden or _armed_verb != &"")

func offer_path() -> Control:
	return _offer_path if _offer_path != null and is_instance_valid(_offer_path) else null

# Hide / show it (the heading's button). Public for the tests.
func set_offer_path_hidden(hidden: bool) -> void:
	if hidden == _offer_path_hidden:
		return
	_offer_path_hidden = hidden
	_refresh()

func _on_select_head_btn() -> void:
	if _offer_path_wanted():
		set_offer_path_hidden(not _offer_path_hidden)
	else:
		open_optimal_path()

func _refresh_select_head_btn() -> void:
	if _select_head_btn == null or not is_instance_valid(_select_head_btn):
		return
	if not _offer_path_wanted():
		_select_head_btn.text = "→  Optimal Path"
		_select_head_btn.tooltip_text = "The shortest road from here to the Amulet, rung by rung."
	elif offer_path_shown():
		_select_head_btn.text = "Hide"
		_select_head_btn.tooltip_text = "Put the Optimal Path window away."
	else:
		_select_head_btn.text = "→  Optimal Path"
		_select_head_btn.tooltip_text = "Show the Optimal Path again: the games on offer, best first, and their roads."

func _render_offer_path() -> void:
	# A NEW OFFERING opens it again: a Hide is for the offering it was pressed on.
	var here: String = "%s|%d" % [String(GameState.current_game_id), GameState.games_played]
	if here != _offer_path_for:
		_offer_path_for = here
		_offer_path_hidden = false
	_refresh_select_head_btn()
	if not offer_path_shown():
		_dismiss_offer_path()
		return
	var rows: Array = _offer_rows()
	var sig: String = "%s|%s|%s|%s|%d|%d" % [String(GameState.current_game_id),
		String(GameState.goal_game_id()), String(_armed_verb), JSON.stringify(rows.map(func(r):
			return [String(r["slot"]), r["index"], r["steps"], r.get("flag", ""), r["shields"]])),
		GameLoop2.bashed.size(), int(GameState.carrying_amulet)]
	if offer_path() != null and sig == _offer_path_sig:
		return
	_offer_path_sig = sig
	var keep: StringName = &""
	var at: Variant = null
	var mini: bool = false
	if offer_path() != null:
		var sel: Array = _offer_path.get("_selected")
		keep = StringName(sel[0]) if not sel.is_empty() else &""
		at = _offer_path.panel_position()
		mini = bool(_offer_path.get("_minimized"))
		_drop_offer_path()
	var choice_ids: Array = rows.map(func(r): return r["slot"])
	var m = load(RUN_MAP_MODAL_SCRIPT).new()
	m.name = "OfferPath"
	m.start(self, GameState.current_game_id, GameState.goal_game_id(), choice_ids, {
			"choices": rows,
			"selected": keep,
			"offer_chart": false,
			"travel": func(i: int): pick(i),
			"open": func(i: int): open_choice(i),
			"armed": func() -> StringName: return _armed_verb,
			"aim_colors": {&"bash": BASH_ORANGE, &"transmute": UITheme.ACCENT},
			"inventory": func(): return peek_inventory(),
			"to_full": func(): open_full_map(),
		})
	# Its own Close (or Escape) is a Hide: the checklist behind it stays.
	m.finished.connect(func():
		if _offer_path == m:
			_offer_path = null
			_offer_path_sig = ""
			_offer_path_hidden = true
			_refresh_select_head_btn())
	_offer_path = m
	# Bound to the window, so a call it is freed before is dropped with it.
	if at != null:
		m.place_at.call_deferred(at)
	if mini:
		m.set_minimized.call_deferred(true)

# Take the window down without counting it as the player's Hide.
func _drop_offer_path() -> void:
	var m = _offer_path
	_offer_path = null
	if m == null or not is_instance_valid(m):
		return
	m.close_node_card()
	var layer: Node = m.get_parent()
	if layer is CanvasLayer:
		layer.queue_free()
	else:
		m.queue_free()

func _dismiss_offer_path() -> void:
	_drop_offer_path()
	_offer_path_sig = ""

# Every offered game as a row: the ranked rows (`_ranked_rows`), plus the line
# that says what the card's badges used to.
func _offer_rows() -> Array:
	var rows: Array = _ranked_rows()
	for r in rows:
		var f: Array = _offer_flag(_choices[int(r["index"])])
		if not f.is_empty():
			r["flag"] = f[0]
			r["flag_color"] = f[1]
			r["flag_tip"] = f[2]
	return rows

# [text, colour, tip] for what makes this card stand out, or [] for nothing.
func _offer_flag(choice: Dictionary) -> Array:
	var game: GameData = choice.get("game")
	var slot: StringName = _offering.slot_of(choice) if _offering != null else StringName(choice.get("slot", &""))
	var bits: Array = []
	var color: Color = UITheme.GOLD
	var tip: String = ""
	if bool(choice.get("boss", false)):
		bits.append("☠ Boss")
		color = UITheme.DANGER
	if choice.has("rift_key"):
		var dest: GameData = Data.get_game(StringName(choice["rift_key"]))
		var free: bool = bool(choice.get("free_rift", false))
		bits.append(("🌀 Rift → %s" if free else "🗝 Rift → %s")
			% (dest.display_name if dest != null else String(choice["rift_key"])))
		color = UITheme.RIFT
		tip = "Free — this place opens it." if free else "Spends a Rift Key."
	elif RunGraph.is_rift_game(slot):
		bits.append("🌀 Rift")
		color = UITheme.RIFT
		tip = "It came through a rift: no known influence on this map."
	if ShopSystem.is_shop(slot):
		bits.append("🛒 Shop")
		if bits.size() == 1:
			color = UITheme.SHOP_GREEN
	if bool(choice.get("repeat", false)):
		bits.append("⚡ +%d Dash" % REPEAT_BEAT_DASH)
		if bits.size() == 1:
			color = DASH_BLUE
		tip = "You have played %s already this run — beat it again and it pays %s." % [
			game.display_name if game != null else "it", Plural.count(REPEAT_BEAT_DASH, "Dash charge")]
	var keys: int = 0 if choice.has("rift_key") or bool(choice.get("amulet", false)) \
		or _offering == null else _offering.key_road_count(slot)
	if keys > 0:
		bits.append("🗝%d" % keys)
	if bits.is_empty():
		return []
	return ["  ".join(bits), color, tip]

func _show_preview(index: int) -> void:
	if _offering != null:
		_offering.show_preview(index)

func _clear_hover_grant() -> void:
	if _offering != null:
		_offering.clear_hover_grant()

func _enemy_hidden(choice: Dictionary) -> bool:
	return _offering.enemy_hidden(choice) if _offering != null else false

func _bodies_note(choice: Dictionary) -> String:
	return _offering.bodies_note(choice) if _offering != null else ""

# The Amulet, by name.
#
# It used to be the run's one secret until a start had been committed to: the
# picker quoted the DISTANCE and the maps drew the destination as an unnamed box.
# That is over — the Amulet is named from the first screen of the run, because
# choosing a start is a routing decision and the game the road ends on is half of
# what makes one road different from another.
#
# Falls back to "the Amulet" rather than an empty string, so the lines that quote
# it still read as sentences before an amulet has been rolled (the main menu's
# custom-run preview, and any test that builds a card without a run).
func amulet_name() -> String:
	var game: GameData = Data.get_game(GameState.goal_game_id())
	return game.display_name if game != null else "the Amulet"

# The distance line every start card wears, and the same line inside the popup it
# opens. One function because the two must not drift. It used to name the Amulet
# ("5 games from Guild of Dungeoneering"), but the start screen's header names it
# in large type right above the cards, so the cards say only how far, in the same
# words the offering's cards use later in the run.
func _start_distance_text(hops: int) -> String:
	return amulet_distance_text(hops)

# The same fact on an ORDINARY offered card, where it used to be missing: how far
# that game stands from the Amulet. The distance was on the start cards and then
# nowhere — every card after the first said which way it went (route_note, inside
# the popup) but never how far there was left to go, which is the number the whole
# run is counting down.
#
# It says "the Amulet" rather than naming the game, unlike _start_distance_text:
# the card is 150px wide and a title like "Guild of Dungeoneering" spends the row
# on a name the header and the popup are both already saying. The tooltip names
# it, so the card stays scannable and the fact is still one hover away.
#
# Empty ON the Amulet itself — the card's flag row is already saying 🏆 THE AMULET
# a line above, and "0 games away" under it would be noise.
func amulet_distance_text(hops: int) -> String:
	if hops < 0:
		return "⛔ No route to %s" % GameState.goal_word()
	if hops == 0:
		return ""
	return "%d from %s" % [hops, GameState.goal_word()]

# --- the report checklist ---------------------------------------------------
#
# The left column in both its states — the standing list while you're choosing,
# the tick-box report step while you're playing — and the pairing between a
# checklist row and a body on the board all live in ReportChecklist. The page
# owns the two containers it fills (_verify_box, _launch_row) and decides when it
# is rebuilt; these forwards keep the names the rest of this file, and the tests,
# already call. A few of them (verify_row, hover_targets, light_bodies) have no
# caller left in here and exist for the tests, which drive the checklist through
# the page the way a player does.

# Both read every body's goal several times over and change none of them, so the
# Bolster auras are held for the length of the build (see `_refresh`).
func _populate_play_panel() -> void:
	if _checklist != null:
		GameLoop2.hold_auras()
		_checklist.populate_play_panel()
		GameLoop2.release_auras()

func _populate_standing_checklist() -> void:
	if _checklist != null:
		GameLoop2.hold_auras()
		_checklist.populate_standing()
		GameLoop2.release_auras()

func _resolve_event_goal_rows() -> void:
	if _checklist != null:
		_checklist.resolve_event_goals()

func _announce_status_penalties(res: Dictionary) -> void:
	if _checklist != null:
		_checklist.announce_status_penalties(res)

func _bind_row_to_body(row: Control, instance: int, paint: Callable) -> void:
	if _checklist != null:
		_checklist.bind_row_to_body(row, instance, paint)

func _light_bodies(instances: Array) -> void:
	if _checklist != null:
		_checklist.light_bodies(instances)

func _on_enemy_hovered(instance: int, hovered: bool) -> void:
	if _checklist != null:
		_checklist.on_enemy_hovered(instance, hovered)

func _hover_targets(frame: Control) -> Array:
	return _checklist.hover_targets(frame) if _checklist != null else [frame]

func _verify_row(text: String, color: Color, emphasise: bool,
		enemy: GoalEnemyData = null, character: CharacterData = null,
		instance: int = 0) -> Dictionary:
	return _checklist.verify_row(text, color, emphasise, enemy, character, instance)

# Open the tier-list rating prompt for `game` (1-10 + optional notes). Submitting
# records the score via TierList, which drops the game into the Unranked tray the
# first time. Whether the BOARD then opens is the player's call and lives on the
# modal's second button: "Confirm" saves the score and leaves them on the select
# screen, "★ Rank it on the tier list" saves the same score and opens the board on
# this game so it can be put in a row while it is still fresh. Scoring and tiering
# are two decisions and the prompt no longer makes one of them for you. "Maybe
# later" just closes, and takes them nowhere — declining to rate shouldn't hand
# them a screen they didn't ask for. Pre-fills when already rated so the player
# updates rather than starts over.
func _prompt_rating(game: GameData) -> void:
	if game == null:
		return
	var modal = load(RATE_GAME_MODAL_SCRIPT).new()
	modal.setup(game.id, game)
	modal.submitted.connect(func(score: int, notes: String):
		TierList.set_rating(game.id, score, notes)
		# ASKED BEFORE THE FREE: `wants_ranking` is state on the modal, and
		# queue_free'ing it first would be reading through a node on its way out.
		var rank_now: bool = modal.wants_ranking()
		modal.queue_free()
		if rank_now:
			open_tier_list(game.id))
	modal.dismissed.connect(func(): modal.queue_free())
	add_child(modal)

# --- the screens the run can put in front of itself ------------------------
#
# Four of them, all reachable from the `☰ Menu`: the compendium, the tier board,
# the manual and the settings panel. Each REPLACES the run rather than sitting
# over it — a full-screen page with its own header and its own way out — and each
# is an ordinary Control that mounts on whatever parent it is handed.
#
# THE PROBLEM THEY ALL SHARE is the run's pinned header bar, which floats at
# `UITheme.Layer.HEADER` over everything on this page, their own Close button
# included. The tier board used to solve that by standing the bar DOWN for as
# long as it was up, which works and is one more piece of state to get wrong.
# They go on a layer above the bar instead and cover it themselves, which is what
# the Atlas and the end-of-run verdict have always done.
#
# `build` is handed the layer to mount on and returns the screen. The layer is
# freed with whatever it was holding, so a screen closing on its own terms (its
# Close, an Escape) does not leave an empty CanvasLayer on the page per visit.
func _open_full_screen(build: Callable) -> Node:
	var layer := CanvasLayer.new()
	layer.layer = UITheme.Layer.FULL_SCREEN
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var screen: Node = build.call(layer)
	if screen == null:
		layer.queue_free()
		return null
	# CAPTURED BY ID, not by reference. The obvious `func(): layer.queue_free()`
	# captures the layer itself, and this signal fires precisely when things are
	# being torn down — so freeing the layer first (which frees the screen, which
	# fires this) hands the lambda a dangling capture and Godot reports "Lambda
	# capture at index 0 was freed". An int cannot dangle.
	var layer_id: int = layer.get_instance_id()
	screen.tree_exiting.connect(func():
		var held: Object = instance_from_id(layer_id)
		if held != null and is_instance_valid(held):
			(held as Node).queue_free())
	return screen

# The tier-list board over the run. Its own method so the rating flow, the menu
# and any future entry point open it the same way, and so a headless test can
# drive it.
func open_tier_list(focus_id: StringName = &"") -> Node:
	return _open_full_screen(func(host): return load(TIER_LIST_SCREEN_SCRIPT).open(host, focus_id))

# The compendium, mid-run. "What does this item do", "have I met this enemy" and
# "what did I score that game" are questions a run raises, and answering them
# used to mean quitting to the main menu.
func open_collection() -> Node:
	return _open_full_screen(func(host): return load(COLLECTION_SCRIPT).open(host))

# Display, audio and the rest. F11 already worked mid-run; this is the rest of
# that panel.
func open_settings() -> Node:
	return _open_full_screen(func(host): return load(SETTINGS_MODAL_SCRIPT).open(host))

# Whether the pinned header bar is drawn. The page keeps its inset either way —
# a screen standing in front of it is not a cue to reflow what is behind it.
func _show_header(shown: bool) -> void:
	if _header_layer != null and is_instance_valid(_header_layer):
		_header_layer.visible = shown
	# A bar that isn't drawn is standing on nothing, and a screen that stood in
	# front of it must not be pushed down by a strip it can't see.
	_publish_header_strip(shown)

# The instances the player ticked as fulfilled this game.
func _ticked_fulfilments() -> Array:
	return _checklist.ticked_fulfilments() if _checklist != null else []

# The same list, with the goals this report cannot honestly honour dropped
# (§7.7). `won` is whether the game was actually beaten — a loss and an escape
# are both false, because neither is a game beaten.
#
# Only the `Ticked: game beaten` rows are ever dropped. Every other tick resolved
# the moment it was confirmed, mid-game, and has nothing to do with how the game
# ended.
func _honoured_fulfilments(won: bool) -> Array:
	var ticked: Array = _ticked_fulfilments()
	if won:
		return ticked
	var out: Array = []
	for inst in ticked:
		var e: GoalEnemyData = GameLoop2.entry_for(int(inst)).get("enemy")
		if e == null or not e.settled_by_beating():
			out.append(inst)
	return out

# The ticked STATUS rows, in the shape beat_game's `claims` wants (§13). Returned
# even when nothing at all is ticked: an EMPTY report is the answer a missed
# `demand` is billed for, and a caller handed {} could not tell "nothing was
# ticked" from "no checklist asked".
func _ticked_status_claims() -> Dictionary:
	if _checklist == null:
		return {"status_goals": [], "bonuses": [], "instead": []}
	return _checklist.ticked_status_claims()

# Apply one level-up for the 2.0 character (§3.1): its level_up_stats plus the
# reward, then re-roll for a Crown-style bonus level. Reuses GameState's existing
# apply_level_up_stats (its stat vocabulary already covers the 2.0 verbs) and the
# grant_chest/add_loot reward paths — no combat machinery. Capped so a 100%
# bonus-chance item can't loop forever.
# Returns WHAT IT PAID, so the haul screen can show it (see `_post_snapshot`'s
# `level_up`): {levels, condition, reward, stats: ["+1 Scramble", …]}. Empty when
# no level was taken. A level-up's payout used to be invisible unless it happened
# to be a chest — the stat gains landed silently on the header bar and Rodney's
# loot appeared in the pack with nothing said — which on the one screen that
# exists to say what the evening earned is the wrong place to be quiet.
func _apply_level_up() -> Dictionary:
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	if ch == null or ch.level_up_condition == "":
		return {}
	var bonus_levels: int = 0
	var stats: Array = []
	while true:
		# One level, stats and reward — GameState.grant_level_up. What is left here
		# is the two things that are about EARNING one rather than about what one is
		# worth: the condition checked above, and the bonus-level chain below.
		# Potion of Raise Level calls the same function with neither.
		#
		# The stat lines are collected across the WHOLE chain: a Crown-doubled level
		# paid twice, and a screen that reported one of them would be under-counting
		# the relic that caused it.
		stats.append_array(GameState.grant_level_up(_rng))
		if bonus_levels >= 10 or not _roll_bonus_level_up():
			break
		bonus_levels += 1
	# A LEVEL-UP THAT MEANS "PERFECTED" SETS THE FLAG, so perfect-aware items can
	# fire on it. Zoe's is the one — and the reason this is a LIST of wordings
	# rather than the single `contains("perfect")` it used to be is that the test
	# below it has already caught this failing once.
	#
	# The goals are authored in the workbook's `goals` sheet now (§7.7) and were
	# rewritten into one voice in a single pass; Zoe's went from "Perfect a Game"
	# to "Beat a game without losing", which contains no "perfect" at all. Nothing
	# errored. The flag simply stopped being set, and the symptom would have been a
	# perfect-aware relic that never fires for the one character built around it.
	#
	# This is prose-matching and prose-matching is fragile, which is the honest
	# thing to say about it: the condition has no machine-readable side and giving
	# it one is a column on the sheet, not a change to make in passing.
	# `test_redesign2.gd` pins Zoe's condition against this list so the next
	# rewrite fails a test instead of failing silently.
	if _means_perfected(ch.level_up_condition):
		GameState.last_game_perfected = true
	return {"levels": bonus_levels + 1, "condition": ch.level_up_condition,
		"reward": ch.level_up_reward, "stats": stats}

# The wordings a level-up condition uses to mean "you beat it without losing".
# Lowercase, matched as substrings. See `_means_perfected`.
const PERFECTED_WORDINGS := ["perfect", "without losing"]

# Does this level-up condition mean the game was PERFECTED? Public-ish so the
# test that pins Zoe's wording can ask the same question the level-up does,
# rather than quoting the answer.
func _means_perfected(condition: String) -> bool:
	var text: String = condition.to_lower()
	for wording in PERFECTED_WORDINGS:
		if text.contains(wording):
			return true
	return false

# Bank one enemy defeat against both records that care about it: the game it
# happened at, and the character who was playing.
func _record_defeat(game: GameData, enemy: GoalEnemyData) -> void:
	GameStats.record_enemy_beaten(game.id, enemy.id)
	GameStats.record_character_enemy(GameState.character_id, enemy.id)

# Crown (§8): true if any owned item's bonus_level_up_chance rolls a hit. Luck is
# for it (Favour.HIGH, the owner, 3 Dec 2026): the extra level is what a Crown is
# held for.
func _roll_bonus_level_up() -> bool:
	for it in GameState.inventory:
		if it is ItemData and it.bonus_level_up_chance > 0.0 and Stats.roll_chance(
				Stats.run_rng(), it.bonus_level_up_chance * 100.0, Stats.Favour.HIGH):
			return true
	return false


# The line beside the cover on the report panel — and it is now ONLY the one
# thing here the player cannot read off something else on the page.
#
# It used to open with "Now playing: <game>" over the box art of that very game,
# and follow it with a sentence naming the bodies that walked on when the card was
# taken. Both were the page quoting itself: the cover directly above says which
# game this is, and what walked on is standing on the board and written into the
# checklist under it (GameLoop2.arrivals). What is left is the one fact that is
# nowhere else — a rematch pays a Dash — so most of the time this is empty and the
# cover stands on its own.
func _now_playing_text() -> String:
	if _chosen.is_empty() or not bool(_chosen.get("repeat", false)):
		return ""
	return "[color=#80d9ff]⚡ Already beaten this run — beating it again grants +%d Dash.[/color]" % REPEAT_BEAT_DASH

# --- the run's numbers, where they are spent ------------------------------
#
# There is no HUD strip any more. It was twelve numbers across the top of the
# page, then two (Health and Shields) plus a status strip once the verbs moved
# out — and those last two were never its own reading anyway: the BOARD draws the
# hero with `♥ hp/max` under the portrait, the shield pips over it, and the
# player's status pips between them (BattlefieldView._hero_hp / _hero_shields /
# _hero_statuses). The panel was quoting the board back at itself for 44px and a
# separator, so it is gone and the board is the one place the player's own state
# is drawn.
#
# What is left is the two chip rows, each under the thing its charges are spent
# on. They repaint together, and they repaint off the same signals the HUD did:
# an item from a kill-drop or a chest can hand you a Bash between one frame and
# the next, and the number on screen has to agree immediately.
# The always-on Health readout. Mounted on the header rather than in the stats
# strip so that nothing — no modal, no reward screen, no scroll position — can
# put it out of sight. Repainted from _refresh_stats, which every hp_changed and
# stats_changed already routes through.
# The character's token, at the head of the header. Repainted from
# _refresh_stats like the two chips beside it — a run can only change character
# by starting over, but the header is built once and start_run() does not rebuild
# it, so the art has to be able to follow the id.
const CHARACTER_CHIP := 26

func _build_character_chip() -> Control:
	var wrap := PanelContainer.new()
	wrap.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.PANEL, 8, 5, 1, UITheme.ACCENT.lerp(UITheme.BORDER, 0.4)))
	wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	wrap.add_child(row)
	# THE FRACTURE, left of the token (docs/fracture-design.md §6): the level this
	# run is played at, which the board's harder numbers come from and nothing
	# else on the page names. Nothing at Fracture 0, the ordinary game.
	_fracture_chip = Label.new()
	_fracture_chip.name = "FractureChip"
	_fracture_chip.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	_fracture_chip.add_theme_color_override("font_color", Fracture.COLOR)
	_fracture_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fracture_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_fracture_chip)
	# THE PLAYER, LEFT OF THE CHARACTER (the owner, 13 Nov 2026): the run is a
	# player playing a character, read left to right, the way it was picked.
	_player_chip = UITheme.crisp_tex(null, CHARACTER_CHIP)
	_player_chip.name = "PlayerChip"
	_player_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_player_chip)
	_character_chip = UITheme.crisp_tex(null, CHARACTER_CHIP)
	# The token answers a hover with who it is — the name is not written out,
	# because the header's job here is the picture and a name would cost the route
	# strip beside it the width it is drawn in.
	_character_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_character_chip)
	# THE LEVEL, against the token. It is the one number about the character that
	# CHANGES during a run — the stats a level pays are spread across the board, the
	# pack and the verb chips, so the level itself was the only thing that could say
	# "you have grown" in one glance, and it was written down nowhere on the run
	# screen at all. Four characters wide at most ("Lv. 9"), which is what lets it
	# ride the header beside the token rather than costing the route strip a name's
	# worth of room.
	_level_chip = Label.new()
	_level_chip.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	_level_chip.add_theme_color_override("font_color", UITheme.GOLD)
	_level_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_level_chip)
	# HUNGER, top left beside the token (the owner, 13 Nov 2026): the stomach as
	# five pips, and the Eat button while there is something to eat.
	# FIVE HUNGER ICONS, not a word and a bar (the owner, 14 Nov 2026): one per
	# point the stomach can hold, lit for each point it does. The picture is the
	# worn Hunger icon, else the basic 🍗 (Cosmetics.hunger_art); drawn, never
	# written, so no glyph swap is involved.
	_hunger_chip = HoverRow.new()
	_hunger_chip.name = "HungerChip"
	_hunger_chip.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	_hunger_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	_hunger_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hunger_pips.clear()
	for _i in range(HungerSystem.MAX):
		var pip := UITheme.crisp_tex(null, HUNGER_PIP)
		pip.mouse_filter = Control.MOUSE_FILTER_PASS
		_hunger_chip.add_child(pip)
		_hunger_pips.append(pip)
	row.add_child(_hunger_chip)
	Cosmetics.changed.connect(_paint_hunger_chip)
	# The screen size of an icon follows the window, so a resize re-shrinks it.
	get_viewport().size_changed.connect(_paint_hunger_chip)
	_eat_btn = Button.new()
	_eat_btn.name = "EatButton"
	_eat_btn.text = "Eat"
	_eat_btn.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	_eat_btn.pressed.connect(begin_eating)
	row.add_child(_eat_btn)
	GameState.hunger_changed.connect(func(_h): _paint_hunger_chip())
	GameState.inventory_changed.connect(_paint_hunger_chip)
	row.add_child(_build_deal_chip())
	_character_wrap = wrap
	_paint_character_chip()
	return wrap

# THE DEAL CHANCE (DealRooms): Batsaac's odds of a deal door after this game, if it
# ends with no enemy having taken any Health. Split the way Repentance's HUD splits
# it — the chance a door opens, shared between the Devil and the Angel by the coin
# flips that would decide which.
func _build_deal_chip() -> Control:
	_deal_chip = HBoxContainer.new()
	_deal_chip.name = "DealChip"
	_deal_chip.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	_deal_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	_deal_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for kind in [DealRooms.DEVIL, DealRooms.ANGEL]:
		var icon := UITheme.crisp_tex(DealRooms.icon_art(kind), DEAL_ICON)
		icon.mouse_filter = Control.MOUSE_FILTER_PASS
		_deal_chip.add_child(icon)
		var lbl := Label.new()
		lbl.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
		lbl.add_theme_color_override("font_color",
			DealRooms.DEVIL_COLOR if kind == DealRooms.DEVIL else DealRooms.ANGEL_COLOR)
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		_deal_chip.add_child(lbl)
		if kind == DealRooms.DEVIL:
			_deal_devil_lbl = lbl
		else:
			_deal_angel_lbl = lbl
	# _refresh_stats repaints it with the chips beside it (every hp_changed and
	# stats_changed); the board moving is the one thing it hears about itself, since
	# a floor boss falling or a hit landing is what moves the odds.
	GameLoop2.loop_changed.connect(_paint_deal_chip)
	GameState.inventory_changed.connect(_paint_deal_chip)
	_paint_deal_chip()
	return _deal_chip

const DEAL_ICON := 18
const GOAT_HEAD_LINE := "Goat Head: a door always opens after a difficulty up."

# Arguments ignored: it hangs off signals that carry some (hp_changed's two).
func _paint_deal_chip(_a = null, _b = null) -> void:
	if _deal_chip == null or not is_instance_valid(_deal_chip):
		return
	# Batsaac always; anyone else while holding a relic that raises the chance.
	var on: bool = DealRooms.chip_active()
	_deal_chip.visible = on
	if not on:
		return
	var door: float = DealRooms.chip_chance()
	var angel_share: float = DealRooms.angel_chance() / 100.0
	_deal_devil_lbl.text = "%d%%" % roundi(door * (1.0 - angel_share))
	_deal_angel_lbl.text = "%d%%" % roundi(door * angel_share)
	if not DealRooms.active():
		_deal_chip.tooltip_text = _item_deal_tooltip(door)
		return
	var next_game: bool = DealRooms.chip_reads_next_game()
	var parts: Dictionary = DealRooms.chance_parts(-1, next_game)
	var lines := PackedStringArray(["Deal chance after %s: %d%%"
		% ["the next game" if next_game else "this game", roundi(door)]])
	if bool(parts["sure"]):
		lines.append(GOAT_HEAD_LINE)
	elif String(parts.get("why", "")) != "":
		lines.append("None: %s." % String(parts["why"]))
	else:
		lines.append("Base %d%%" % roundi(float(parts["base"])))
		if float(parts["boss"]) > 0.0:
			lines.append("+%d%% the floor's boss fell with no enemy taking Health"
				% roundi(float(parts["boss"])))
		if float(parts["floor"]) > 0.0:
			lines.append("+%d%% the whole floor went without an enemy taking Health"
				% roundi(float(parts["floor"])))
		if float(parts["items"]) > 0.0:
			lines.append("+%s%% from relics" % str(snappedf(float(parts["items"]), 0.1)))
		if float(parts["mult"]) < 1.0:
			lines.append("×%s — a deal door opened recently" % str(parts["mult"]))
	lines.append("Angel Room chance if a door opens: %d%%" % roundi(DealRooms.angel_chance()))
	if not bool(parts["sure"]):
		lines.append("Any Health an enemy takes this game rules a door out.")
		if DealRooms.guaranteed():
			lines.append(GOAT_HEAD_LINE)
	_deal_chip.tooltip_text = "\n".join(lines)

# The relics' chance, for a player without the mechanic: rolled once a difficulty
# up, after the game it lands in.
func _item_deal_tooltip(door: float) -> String:
	var parts: Dictionary = DealRooms.item_chance_parts()
	var when: String = "after this game" if DealRooms.item_roll_due() \
		else "after the game the next difficulty up lands in"
	var lines := PackedStringArray(["Deal chance %s: %d%%" % [when, roundi(door)]])
	if String(parts.get("why", "")) != "":
		lines.append("None: %s." % String(parts["why"]))
	if bool(parts["sure"]):
		lines.append(GOAT_HEAD_LINE)
	else:
		lines.append("+%s%% from relics" % str(snappedf(float(parts["items"]), 0.1)))
	if float(parts["mult"]) < 1.0 and not bool(parts["sure"]):
		lines.append("×%s — a deal door opened recently" % str(parts["mult"]))
	lines.append("Angel Room chance if a door opens: %d%%" % roundi(DealRooms.angel_chance()))
	return "\n".join(lines)

# The Hunger pips and whether Eat is live. Hidden for a player without Hunger.
func _paint_hunger_chip() -> void:
	if _hunger_chip == null or not is_instance_valid(_hunger_chip):
		return
	var on: bool = HungerSystem.active()
	_hunger_chip.visible = on
	if _eat_btn != null and is_instance_valid(_eat_btn):
		var food: Array = HungerSystem.edible()
		# Shown while there is something to eat; greyed out when full, so the
		# food is never wasted on a stomach that cannot take it.
		_eat_btn.visible = on and not food.is_empty()
		_eat_btn.disabled = HungerSystem.is_full()
		_eat_btn.tooltip_text = ("You are full." if HungerSystem.is_full() else
			"Eat a food from your pack or relics for +1 Hunger.")
	if not on:
		return
	var h: int = GameState.hunger
	var art: Texture2D = Cosmetics.hunger_art()
	for i in range(_hunger_pips.size()):
		var pip: TextureRect = _hunger_pips[i]
		# A big painted icon is shrunk once, properly, to the pip's size in SCREEN
		# pixels (UITheme.shrunk) and drawn 1:1, so nothing softens it again.
		# Pixel art small enough already is drawn as it always was.
		var small: Texture2D = UITheme.shrunk(art, hunger_pip_pixels())
		pip.texture = small
		UITheme.apply_crisp(pip, small)
		if small != art:
			pip.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		# Full, as drawn; empty, a dark ghost of the same picture; and with the
		# stomach empty every one of them tinted red, since there is no lit icon
		# left to say so.
		if i < h:
			pip.modulate = Color.WHITE
		elif h == 0:
			pip.modulate = Color(UITheme.DANGER, 0.55)
		else:
			pip.modulate = HUNGER_EMPTY
	_hover_card(_hunger_chip, "Hunger %d/%d" % [h, HungerSystem.MAX], UITheme.GOLD, ("-1 for each game you finish, +1 from a "
		+ "potion or food.\nAt 0, finishing a game or losing a run costs %d Health.") \
		% HungerSystem.STARVE_DAMAGE)

const HUNGER_PIP := 18

# The Hunger icon's side in SCREEN pixels: the canvas's 18, times the window's
# stretch. Repainted when the window changes size (_build_character_chip).
func hunger_pip_pixels() -> int:
	return maxi(1, roundi(HUNGER_PIP * UITheme.screen_scale(self)))
const HUNGER_EMPTY := Color(1, 1, 1, 0.25)

# THE EAT BUTTON (docs/players-design.md §4): the food in the pack and on the
# relic strip lights up, and clicking one eats it — OwnedPick, the same gesture
# an Identify uses. Backing out eats nothing.
func begin_eating() -> void:
	if not HungerSystem.can_eat():
		return
	begin_owned_pick({
		"candidates": HungerSystem.edible(), "count": 1, "exact": true,
		"verb": "eat", "accent": HungerSystem.COLOR,
		"on_cancel": func(): pass,
	}, func(chosen: Array) -> void:
		for thing in chosen:
			HungerSystem.eat(thing)
		_paint_hunger_chip())

func _paint_character_chip() -> void:
	if _character_chip == null or not is_instance_valid(_character_chip):
		return
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	# The ICON here, and the full portrait on the board: a 26px box is a token's
	# size, and a full figure shrunk into one is a smudge.
	var tex: Texture2D = null
	if ch != null:
		tex = ch.shown_icon()
	_character_chip.texture = tex
	UITheme.apply_crisp(_character_chip, tex)
	if _fracture_chip != null and is_instance_valid(_fracture_chip):
		_fracture_chip.text = Fracture.tag(Fracture.level())
		_fracture_chip.visible = Fracture.level() > 0
		_fracture_chip.tooltip_text = "Fracture %d\n%s" % [Fracture.level(),
			Fracture.ladder_text(Fracture.level())]
	# A character authored without art loses the TOKEN, not the whole chip: the
	# level beside it is a number about the run and it has to be readable whether
	# or not there is a picture to hang it on. The frame only goes when there is no
	# character at all, which is the case where it really would be an empty box.
	_character_chip.visible = tex != null
	if _character_wrap != null and is_instance_valid(_character_wrap):
		_character_wrap.visible = ch != null
	if _level_chip != null and is_instance_valid(_level_chip):
		_level_chip.text = "Lv. %d" % maxi(1, GameState.player_level)
		if ch != null:
			_level_chip.tooltip_text = ("Character level. %s levels up by: %s." % [
				ch.display_name, ch.level_up_condition]) if ch.level_up_condition != "" \
				else "Character level."
	if ch != null:
		_character_chip.tooltip_text = "%s — the character this run is being played as." % ch.display_name
	if _player_chip != null and is_instance_valid(_player_chip):
		var pl: PlayerData = GameState.player()
		# Bare: the token never wears the hat (docs/customization.md §7).
		var ptex: Texture2D = pl.icon if pl != null else null
		_player_chip.texture = ptex
		UITheme.apply_crisp(_player_chip, ptex)
		# A PAINTED token (Batsaac's face, stored at twice the chip) is shrunk, and
		# shrinking wants smoothing: nearest drops three pixels in four and the face
		# comes out as noise. Pixel art (Retro Bat) is never larger than the chip.
		if ptex != null and ptex.get_width() > CHARACTER_CHIP:
			_player_chip.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_player_chip.visible = ptex != null
		if pl != null:
			_player_chip.tooltip_text = "%s — the player this run is played as." % pl.display_name
	_paint_hunger_chip()

func _build_health_chip() -> Control:
	var wrap := HoverPanel.new()
	_health_wrap = wrap
	wrap.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.DANGER.lerp(UITheme.BG_DEEP, 0.85), 0.85), 8, 8, 1, UITheme.DANGER.lerp(UITheme.BORDER, 0.4)))
	wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP)
	wrap.add_child(row)
	_health_chip = Label.new()
	_health_chip.add_theme_font_size_override("font_size", UITheme.FONT_HEAD)
	_health_chip.add_theme_color_override("font_color", Color(1.0, 0.62, 0.62))
	row.add_child(_health_chip)
	# The shields that stay, as SHIELDS — the same sprite the board draws over the
	# hero, so the pool a player learns to recognise on the board is the one they
	# are looking at up here. It was a `◈` glyph on the end of the Health string,
	# which is the one place in the run those shields are ever mentioned while no
	# board is on screen and the one shape nothing else taught. Hidden outright at
	# zero: an empty shield chip reads as armour you have.
	_shield_chip_art = UITheme.crisp_tex(Cosmetics.shield_art(), 18)
	_shield_chip_art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_shield_chip_art)
	_shield_chip = Label.new()
	_shield_chip.add_theme_font_size_override("font_size", UITheme.FONT_HEAD)
	_shield_chip.add_theme_color_override("font_color", BattlefieldView.SHIELD_BLUE)
	row.add_child(_shield_chip)
	_paint_health_chip()
	return wrap


# The purse, immediately right of Health in the header (§14). It sits there for
# the same reason Health does: it is a number the player has to be able to check
# without leaving whatever is mounted over the board, and a shop's prices are
# meaningless without it. Health first, gold second — one ends the run, the other
# only decides what you can afford.
func _build_gold_chip() -> Control:
	var wrap := HoverPanel.new()
	wrap.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.GOLD.lerp(UITheme.BG_DEEP, 0.88), 0.85), 8, 8, 1, UITheme.GOLD.lerp(UITheme.BORDER, 0.4)))
	wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_gold_chip = Label.new()
	_gold_chip.add_theme_font_size_override("font_size", UITheme.FONT_HEAD)
	_gold_chip.add_theme_color_override("font_color", UITheme.COIN_GOLD)
	_hover_card(wrap, "Gold", UITheme.COIN_GOLD, ("+%d per enemy you defeat, +%d per boss."
		+ "\nSpend it at shops; it's lost when the run ends.") % [
			GameLoop2.GOLD_PER_ENEMY, GameLoop2.GOLD_PER_BOSS])
	wrap.add_child(_gold_chip)
	_paint_gold_chip()
	return wrap

func _paint_gold_chip() -> void:
	if _gold_chip == null or not is_instance_valid(_gold_chip):
		return
	_gold_chip.text = "◉  %d" % GameState.gold
	Cosmetics.apply_glyph(_gold_chip)   # a worn gold icon in place of the ◉
	# Dimmed at zero: an empty purse is worth reading as empty rather than as a
	# number, since it's the state where every shop price is out of reach.
	_gold_chip.add_theme_color_override("font_color",
		UITheme.COIN_GOLD.lerp(UITheme.TEXT_DIM, 0.55) if GameState.gold <= 0 else UITheme.COIN_GOLD)


# THE SHOP BAR (§19.10). It stood in the header beside the purse and was the way
# into a shop from inside a game. Since 11 Nov 2026 it stands in the board's
# DIFFICULTY strip (BattlefieldView.shop_bar) — every body that falls on that
# board fills it — and a shop is only walked into between games (`can_shop_now`).
# So during a game it is a METER; between games it is still pressable, and does
# what the offering's 🛒 button does (`press_shop_bar`).
#
# SMALL, because the strip's height is the page's 720p fit: a 14px cart, an 8px
# bar and 2px of padding keep it inside the line the DIFFICULTY heading already is.
func _build_shop_bar_chip() -> Control:
	var btn := HoverButton.new()
	btn.name = "ShopBarChip"
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.focus_mode = Control.FOCUS_NONE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 6
	row.offset_right = -6
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn.add_child(row)
	var cart := Label.new()
	cart.name = "Cart"
	cart.text = "🛒"
	cart.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	cart.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(cart)
	_shop_bar_fill = ProgressBar.new()
	_shop_bar_fill.show_percentage = false
	_shop_bar_fill.custom_minimum_size = Vector2(40, 8)
	_shop_bar_fill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_shop_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shop_bar_fill.add_theme_stylebox_override("background",
		UITheme.flat(Color(0, 0, 0, 0.5), 4, 0, 1, UITheme.SHOP_GREEN.lerp(UITheme.BORDER, 0.5)))
	_shop_bar_fill.add_theme_stylebox_override("fill", UITheme.flat(UITheme.SHOP_GREEN, 4, 0))
	row.add_child(_shop_bar_fill)
	var count := Label.new()
	count.name = "Count"
	count.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(count)
	btn.pressed.connect(func(): press_shop_bar())
	# The row is laid out by hand inside a Button, so the button is told its size.
	row.minimum_size_changed.connect(func(): btn.custom_minimum_size = row.get_combined_minimum_size() + SHOP_BAR_PAD)
	_shop_bar_chip = btn
	_paint_shop_bar()
	btn.custom_minimum_size = row.get_combined_minimum_size() + SHOP_BAR_PAD
	return btn

const SHOP_BAR_PAD := Vector2(12, 2)

func _paint_shop_bar() -> void:
	_paint_shop_btn_face()
	if _shop_bar_chip == null or not is_instance_valid(_shop_bar_chip):
		return
	var here: StringName = GameState.current_game_id
	var target: int = ShopSystem.bar_target()
	var full: bool = ShopSystem.bar_full()
	var shop_here: bool = ShopSystem.is_shop(here)
	var can_open: bool = ShopSystem.can_open_at(here) and not GameLoop2.run_over
	# Pressable only BETWEEN games; during one it is the meter and nothing else.
	var between: bool = can_shop_now()
	var live: bool = (shop_here or can_open) and between
	_shop_bar_fill.max_value = target
	_shop_bar_fill.value = mini(GameState.shop_bar, target)
	var count: Label = _shop_bar_chip.find_child("Count", true, false)
	# NUMBERS ONLY (the owner, 12 Nov 2026: "the words open shop only on the game
	# choice area"). The bar is a meter; the 🛒 button on the offering is the one
	# place that says Shop or Open Shop, and the one way in.
	count.text = "%d / %d" % [mini(GameState.shop_bar, target), target]
	live = false
	count.add_theme_color_override("font_color",
		UITheme.SHOP_GREEN.lerp(Color.WHITE, 0.4) if live else UITheme.TEXT_DIM)
	_shop_bar_chip.disabled = not live
	_shop_bar_chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if live \
		else Control.CURSOR_ARROW
	var green: Color = UITheme.SHOP_GREEN
	var rest := UITheme.flat(green.lerp(UITheme.BG, 0.62) if live else Color(UITheme.SUCCESS.lerp(UITheme.BG_DEEP, 0.88), 0.85),
		8, 0, 2 if live else 1, green if live else green.lerp(UITheme.BORDER, 0.6))
	_shop_bar_chip.add_theme_stylebox_override("normal", rest)
	_shop_bar_chip.add_theme_stylebox_override("disabled", rest)
	_shop_bar_chip.add_theme_stylebox_override("hover",
		UITheme.flat(green.lerp(UITheme.BG, 0.42), 8, 0, 2, green.lerp(Color.WHITE, 0.3)))
	_shop_bar_chip.add_theme_stylebox_override("pressed", rest)
	var tip: String = ("Each enemy you defeat fills this by 1 (bombs don't). When full, it "
		+ "opens a shop at a game without one, for the rest of the run. Each shop makes "
		+ "the next one cost 1 more kill.\n\n")
	if not between and not GameLoop2.run_over and (shop_here or can_open):
		tip += ("Shop here" if shop_here else "Full") \
			+ ": its 🛒 button appears after this game."
	elif shop_here:
		tip += "Shop here: press 🛒 Shop below the games."
	elif can_open:
		tip += "Full: press 🛒 Open Shop below the games."
	elif full:
		tip += "Full. Extra kills are lost until you can open a shop."
	else:
		tip += "%d more to go." % (target - GameState.shop_bar)
	_hover_card(_shop_bar_chip, "Shop bar", UITheme.SHOP_GREEN, tip)

func _paint_health_chip() -> void:
	if _health_chip == null or not is_instance_valid(_health_chip):
		return
	# THE SHIELDS THAT STAY RIDE THE HEALTH CHIP (§4.3). They are the one pool gained off
	# the board — a pill taken on the overworld, a game Barricade banked — so they
	# have to be readable when no board is on screen, and the number they matter
	# most beside is the one they are standing in front of.
	_health_chip.text = "♥  %d / %d" % [GameState.hp, GameState.max_hp]
	Cosmetics.apply_glyph(_health_chip)   # a worn Health icon in place of the ♥
	var health_tip: String = "At 0 the run ends."
	if _shield_chip != null and is_instance_valid(_shield_chip):
		var shields: int = GameState.bonus_shields
		_shield_chip.text = str(shields)
		_shield_chip.visible = shields > 0
		_shield_chip_art.visible = shields > 0
		# The tooltip goes on the pair rather than on Health: they are two readings
		# in one chip, and hovering the shield to be told about your Health is the
		# chip answering the wrong question.
		# One card for the pair, on the panel round them: the Shields are a line of
		# it while there are any.
		if shields > 0:
			health_tip += ("\n%s. They last all run and break after this game's "
				+ "Temporary Shields.") % GameState.shields_text(shields)
	_hover_card(_health_wrap, "Health %d/%d" % [GameState.hp, GameState.max_hp],
		Color(1.0, 0.62, 0.62), health_tip)
	# It goes white-hot at a quarter left, because the number people miss is the
	# one that stopped being comfortable rather than the one that hit zero.
	var frac: float = float(GameState.hp) / maxf(1.0, float(GameState.max_hp))
	_health_chip.add_theme_color_override("font_color",
		UITheme.DANGER.lerp(Color.WHITE, 0.35) if frac <= 0.25 else Color(1.0, 0.62, 0.62))


func _on_gold_changed(_amount: int = 0) -> void:
	_paint_gold_chip()
	# A relic that scales off Gold (Padding) wears what it gives right now on the
	# strip, so the strip has to follow the purse — only while one is owned. Once
	# a frame (`_once_a_frame`): a chain of payouts moves the purse many times.
	if GameState.scales_with("gold"):
		_once_a_frame(&"items_for_gold", _refresh_items)


func _refresh_stats(_a = null) -> void:
	_paint_character_chip()
	_paint_deal_chip()
	_paint_health_chip()
	_paint_gold_chip()
	_paint_shop_bar()
	_refresh_select_stats()
	# Luck leans on the lost-run spawn (§3.2), and the tracker button quotes that
	# chance, so a pill or an item that moves Luck mid-game has to repaint it.
	_refresh_attempts()
	# …and the hero with them, because the board is where Health, Shields and the
	# player's statuses are now drawn. These signals used to land on a HUD strip
	# that repainted immediately while the board waited for the next full refresh;
	# with the strip gone they have to reach the hero, or a Hollow Heart taken off
	# a kill-drop raises Max Health with nothing on screen saying so.
	if _board != null:
		_board.refresh_hero()

# --- the stats that moved out of the HUD ------------------------------------

const STAT_FONT := 13

# One stat, as a chip: the glyph, the name and the count, dimmed to nothing when
# there is nothing to spend.
#
# A verb the player can fire FROM HERE is a real button — which is all four of
# them now: Dash and Scramble act on the offering as a whole, and Bash and
# Transmute ARM here and then aim at a card (see the note in
# `_refresh_select_stats`, where they stopped being readouts). What is still a
# readout is a charge with no surface here at all: Push and Bombs are spent on a
# specific enemy, so their tooltip says where, and a charge is never a number with
# no visible way to use it.
# THE HEADER'S AND THE VERBS' HOVERS ARE CARDS (the owner, 24 Dec 2026), like the
# pack's and the board's: a title in the chip's own colour, the facts as lines,
# and after a rest the keywords they name (Shield, Charge…) in small cards below.
# One line per "\n" in `tip`. Called again on every repaint, because a card's
# model is what it shows — setting `tooltip_text` alone would leave it stale.
func _hover_card(node: Control, title: String, accent: Color, tip: String) -> void:
	if node == null or not is_instance_valid(node):
		return
	var lines: Array = []
	for line in tip.split("\n"):
		if line.strip_edges() != "":
			lines.append(line.strip_edges())
	# The title goes without the chip's glyph: a worn icon replaces 🗝 🍀 ♥ ◉ in a
	# Label (Cosmetics.apply_glyph), and a card's title is not one of those.
	var at: int = 0
	while at < title.length() and title[at].to_lower() == title[at].to_upper():
		at += 1   # not a letter: a glyph or the space after it
	title = title.substr(at).strip_edges()
	HoverCard.attach(node, {"title": title, "accent": accent, "lines": lines,
		"keywords": true})

func _stat_chip(text: String, count: int, tint: Color, tip: String,
		fire: Callable = Callable(), armed: bool = false) -> Control:
	var live: bool = count > 0
	if fire.is_valid() and live:
		var b := HoverButton.new()
		# ARMED reads as armed. The offering below has become a row of targets and
		# there is a Cancel above it saying so, but the chip the player pressed is
		# where they will look to find out whether the press took — so it lights: the
		# verb's colour at full strength, a white rim, and a ✓ on the label. Pressing
		# it again is the second way out (`_arm_verb`).
		b.text = ("✓  " + text) if armed else text
		_hover_card(b, text, tint, tip)
		b.add_theme_font_size_override("font_size", STAT_FONT)
		# A PRESSABLE CHIP HAS TO LOOK PRESSABLE. These sat in a row with the readouts
		# and wore the same flat rectangle, only a shade brighter — and a row where
		# some rectangles are buttons and the rest are labels teaches the player that
		# none of them are. So the live ones are drawn as buttons: a heavier rim in the
		# verb's own colour, a filled body rather than a wash of the background, room
		# around the text, and a hand cursor.
		b.custom_minimum_size = Vector2(0, 30)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var idle: StyleBox = UITheme.flat(tint.lerp(UITheme.BG, 0.3 if armed else 0.62),
			6, 10, 2, Color.WHITE if armed else tint.lerp(UITheme.BG, 0.15))
		var over: StyleBox = UITheme.flat(tint.lerp(UITheme.BG, 0.22 if armed else 0.42),
			6, 10, 2, Color.WHITE if armed else tint)
		b.add_theme_stylebox_override("normal", idle)
		b.add_theme_stylebox_override("hover", over)
		b.add_theme_stylebox_override("pressed", over)
		b.add_theme_stylebox_override("focus", over)
		b.add_theme_color_override("font_color", Color.WHITE if armed else tint.lerp(Color.WHITE, 0.35))
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.pressed.connect(fire)
		return b
	var color: Color = tint if live else UITheme.TEXT_FAINT
	var chip := HoverPanel.new()
	_hover_card(chip, text, tint, tip)
	chip.add_theme_stylebox_override("panel",
		UITheme.flat(color.lerp(UITheme.BG, 0.86), 6, 8, 1, color.lerp(UITheme.BG, 0.55)))
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", STAT_FONT)
	label.add_theme_color_override("font_color", color)
	chip.add_child(label)
	return chip

# The charges that are spent CHOOSING — mounted under the offering, because every
# one of them changes what is on the table rather than what is on the board.
func _refresh_select_stats() -> void:
	if _select_stats == null:
		return
	# Everything drawn below is one of these, so the signature is the whole of what a
	# rebuild could possibly change: the four verb counts, Luck (its own chip, and
	# the odds quoted in that chip's tooltip), `_dash_mode`, which decides whether
	# Dash is a live button or a readout, and `_armed_verb`, which decides which chip
	# is lit.
	var luck: int = Stats.get_value(&"luck")
	var sig: String = "%d|%d|%d|%d|%d|%d|%s|%s" % [GameState.bash, GameState.dash_charges,
		GameState.transmute, GameState.scramble, luck, GameState.keys, str(_dash_mode),
		String(_armed_verb)]
	if sig == _select_stats_sig and _select_stats.get_child_count() > 0:
		return
	_select_stats_sig = sig
	_clear(_select_stats)
	# BASH AND TRANSMUTE ARE BUTTONS NOW. They were readouts, with a tooltip pointing
	# at the game card's action row — "spent from a game's card: click one and press
	# Bash" — which meant the one surface counting the charge could not spend it, and
	# the surface that could was a popup about travelling somewhere. They arm here
	# and aim at a card, like the Dash beside them, so a charge and the way to use it
	# are finally the same object.
	#
	# ONLY WHAT THE PLAYER HAS (the owner, 5 Nov 2026: "only show stats like bash
	# when the player has them"). A verb at 0 is not drawn at all: four greyed
	# "0" chips were a row of things you could not do, under the one row you are
	# deciding on. A chip comes back the moment a charge does — the signature above
	# already rebuilds on every count. An ARMED verb is drawn whatever its count,
	# so the chip the player pressed never vanishes mid-aim (none spend before the
	# click on a card, but the armed state must not depend on that).
	if GameState.bash > 0 or _armed_verb == &"bash":
		_select_stats.add_child(_stat_chip("⛏ Bash %d" % GameState.bash, GameState.bash,
			BASH_ORANGE,
			"Destroy an offered game. Another connected game takes its slot. Not the Amulet.",
			arm_bash, _armed_verb == &"bash"))
	if GameState.dash_charges > 0 or _dash_mode:
		_select_stats.add_child(_stat_chip("⚡ Dash %d" % GameState.dash_charges,
			GameState.dash_charges, DASH_BLUE,
			"Travel to any connected game, ignoring the offering.",
			dash if not _dash_mode else Callable()))
	if GameState.transmute > 0 or _armed_verb == &"transmute":
		_select_stats.add_child(_stat_chip("⚗ Transmute %d" % GameState.transmute, GameState.transmute,
			UITheme.ACCENT,
			"Swap an offered game for a random off-map game of the same type.",
			arm_transmute, _armed_verb == &"transmute"))
	if GameState.scramble > 0:
		_select_stats.add_child(_stat_chip("🎲 Scramble %d" % GameState.scramble, GameState.scramble,
			UITheme.GOLD,
			"Redraw the whole offering: new games, each with a new enemy.",
			scramble))
	# Luck rides with the verbs rather than in the header beside Health and Gold,
	# because it is not a resource you spend — it is a thing that is true about
	# every roll the run makes, and the verbs are where the player is already
	# reading what they can do to the offering. Hidden at exactly zero with the
	# verbs (5 Nov 2026), but drawn when NEGATIVE: bad Luck is a thing true about
	# every roll too, and the one the player most needs told.
	if luck != 0:
		_select_stats.add_child(_stat_chip("🍀 Luck %d" % luck, luck, LUCK_GREEN,
			Stats.luck_summary(luck) + "\n"
			+ "Helps every roll with a better side: rarity, events, machines, a lost run's spawn."
			+ "\nA 25%% chance is %s%% for you."
			% EventSystem.percent_text(Stats.effective_chance(25.0, Stats.Favour.HIGH))))
	# RIFT KEYS (docs/rifts-design.md §8), a readout rather than a button: a key is
	# spent by TAKING a rift card, which the offering deals into its empty slots
	# while one is held. Still drawn at zero, so the stat can be found before the
	# first key turns up: when the verbs and Luck went to "only what you have"
	# (5 Nov 2026) the owner kept Keys out of it.
	_select_stats.add_child(_stat_chip("🗝 Keys %d" % GameState.keys, GameState.keys,
		UITheme.RIFT,
		"Rift Keys. While you hold one, empty offering slots get rift cards: games from off the map. Taking one spends a key. Rifts are one-way."))

# The pack strip above the board is built by PackStrip; the page owns the
# container and decides WHEN it is redrawn, the strip decides what goes in it.
# `_phase` is read here rather than there so the strip needs nothing of the
# page's state — only the one bit of it that changes what a token can do.
func _refresh_items() -> void:
	# A page on its way out has nothing to redraw. A camp leaves for the menu from
	# inside a pick's answer (Study, Tinker), and Godot takes the outgoing scene out
	# of the tree at once, so the pick's closing redraw ran on a page with no
	# viewport: an engine error every Study camp (found by the test bot, 4 Dec 2026).
	if not is_inside_tree():
		return
	if _pack != null:
		_pack.rebuild(_phase == Phase.PLAYING)
	refresh_loot_window()

# Redraw the loot toggle and, when it is open, the panel it opens. Public because
# the window itself calls it after a toggle — the window owns whether it is open,
# the page owns when anything gets redrawn.
func refresh_loot_window() -> void:
	if _loot_window == null:
		return
	_loot_window.rebuild(_phase == Phase.PLAYING)

# TAB OPENS THE PACK. The `backpack` action has been sitting in project.godot with
# nothing on the overworld listening for it — only the Collection, which reads it
# to close itself and is never on screen at the same time as this, so the key was
# free. The loot window is the thing you open and shut most often in a run, and it
# is the only pack surface that has to be opened at all.
#
# Not while a modal is up: a drop is being decided, a card is being read, or the
# run is over, and in all three the pack behind them is not the thing the key is
# about. Nothing else on this page takes a key, so this is the whole of its input.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("backpack"):
		return
	if _loot_window == null or _phase == Phase.OVER:
		return
	if _drop_screen() != null:
		return
	if _item_card != null and is_instance_valid(_item_card):
		return
	_loot_window.open = not _loot_window.open
	refresh_loot_window()
	get_viewport().set_input_as_handled()

# Mount the loot window's panel OVER THE BOARD (§4.3). A page child rather than a
# row in the pack, so opening it moves nothing.
#
# It opens on the BATTLEFIELD, directly under the toggle that opened it: the pack
# strip sits on top of the board, so the window drops out of its own button rather
# than appearing across the page from it. The board is also the right thing to
# cover — it is a picture of what is chasing you, which does not change while you
# decide which pill to take, where the offering on the left is the decision you
# might be taking the pill in order to make.
#
# Positioned against `_stage_panel`'s own rect rather than at a hardcoded corner,
# so it lands on the board whatever size the page gave it, and clamped so a narrow
# window can't push it off an edge. Nudged below the header for the same reason
# every modal is: the header is opaque and drawn over the page.
func mount_loot_overlay(panel: Control) -> void:
	unmount_loot_overlay()
	if panel == null:
		return
	_loot_panel = panel
	panel.top_level = true
	add_child(panel)
	_place_loot_overlay()
	# The board's rect is not final when a panel is built mid-frame, and it keeps
	# moving afterwards as the page settles — a toast arriving, the checklist
	# growing a row, a report regrowing the left column. So the placement FOLLOWS
	# the board (see _follow_loot_overlay) rather than being computed once, and one
	# deferred pass catches the settle that has already happened.
	set_process(_wants_process())
	_place_loot_overlay.call_deferred()

func unmount_loot_overlay() -> void:
	if _loot_panel != null and is_instance_valid(_loot_panel):
		_loot_panel.queue_free()
	_loot_panel = null
	_loot_anchor_rect = Rect2()
	set_process(_wants_process())

func _place_loot_overlay() -> void:
	# Deferred from mount_loot_overlay, so it can land after the page has left the
	# tree: a camp's Tinker or Study pick mounts the window and leaves for the menu
	# in the same frame (found by the test bot, 4 Dec 2026).
	if not is_inside_tree():
		return
	if _loot_panel == null or not is_instance_valid(_loot_panel):
		return
	var anchor: Control = _stage_panel if _stage_panel != null and is_instance_valid(_stage_panel) \
		else _left_col
	if anchor == null or not is_instance_valid(anchor):
		return
	# SIZED TO ITS CONTENTS, not to the page. A floating Control is anchored to its
	# parent's rect, and this page is as tall as the whole scrolling document — so
	# left alone the panel stretched to 1043px and hung off the bottom of the
	# window with 700px of its own background under a 258px grid.
	_loot_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_loot_panel.size = _loot_panel.get_combined_minimum_size()
	# CENTRED ON THE BOARD, not pinned to its corner: the board is wider than the
	# window and a panel in the top-left of it reads as something that has come
	# loose. Clamped to the screen afterwards, so a board pushed off the bottom of a
	# short window still leaves the whole panel reachable.
	var on: Rect2 = anchor.get_global_rect()
	_loot_anchor_rect = _stage_panel.get_global_rect() if _stage_panel != null \
		and is_instance_valid(_stage_panel) else on
	var size: Vector2 = _loot_panel.size
	var screen: Vector2 = get_viewport_rect().size
	var x: float = clampf(on.position.x + (on.size.x - size.x) * 0.5,
		4.0, maxf(4.0, screen.x - size.x - 4.0))
	var y: float = clampf(on.position.y + 8.0,
		ModalScaffold.reserved_top + 4.0, maxf(ModalScaffold.reserved_top + 4.0,
			screen.y - size.y - 4.0))
	_loot_panel.global_position = Vector2(x, y)

# Open the reading card for one item. Firing from the card routes through the same
# use_item the token's button does, so there is one spend path.
func open_item_card(item: ItemData) -> void:
	if item == null:
		return
	_close_item_card()
	var active: bool = item.kind == ItemData.ItemKind.USABLE or item.is_charged()
	# The same rule the pack strip's own Use button spends, asked in one place: a
	# CHARGED active fires whenever its bar is full, the report step included, and
	# a USABLE consumable still waits for the game to be reported.
	var usable: bool = active and GameState.can_fire_item(item) \
		and PackStrip.fires_while_reporting(item, _phase == Phase.PLAYING)
	var card := ItemInfoCard.new()
	card.use_requested.connect(use_item)
	_mount_reading_card(card)
	card.setup(item, usable)

# THE READING CARD GETS ITS OWN LAYER, and this is the whole of why: the loot
# window is mounted as a `top_level` child of this page (mount_loot_overlay), and
# `top_level` frees a Control from its parent's TRANSFORM, not from its parent's
# DRAW ORDER. A card added to the page afterwards is a later sibling and so draws
# above the window — until the next `refresh_loot_window()`, which unmounts and
# re-mounts the panel and lands it back on top. Clicking a pill in the pack does
# exactly that: the click opens the card AND repaints the window behind it, so the
# card was drawn, immediately buried under the window's own opaque panel, and the
# gesture read as doing nothing at all.
#
# A CanvasLayer is the only thing a page-child overlay cannot climb back over, and
# LootDropModal already opens the same card this way from the post-combat screen —
# so the two paths now agree instead of one of them being the lucky one.
#
# USE_LAYER (130) is the value that class picked: above the loot window and every
# gameplay modal, below the run's header bar (135), which stays readable over
# everything by design.
const READING_CARD_LAYER := UITheme.Layer.MAP

func _mount_reading_card(card: Control) -> void:
	var layer := CanvasLayer.new()
	layer.layer = READING_CARD_LAYER
	# The card outlives a paused tree the same way the use modal does: a reward
	# screen can be holding the tree still while the player reads what they picked
	# up, and a card that cannot take its own Close button is a soft lock.
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	layer.add_child(card)
	_item_card = card
	# The layer is the card's, so it goes when the card does — and only then, since
	# `close` is what emits `closed` whether it came from the ✕, the scrim, or the
	# page closing the card to open another one.
	card.closed.connect(func():
		if _item_card == card:
			_item_card = null
		if is_instance_valid(layer):
			layer.queue_free())

func _close_item_card() -> void:
	if _item_card != null and is_instance_valid(_item_card):
		_item_card.close()
	_item_card = null

# The hover model for a carried item, kept on the page as the name the shop's
# shelf and the drop modal already reach for. PackStrip.item_hover is the one
# implementation.
func item_hover(item: ItemData, active: bool, ready: bool, reporting: bool) -> Dictionary:
	return PackStrip.item_hover(item, active, ready, reporting)

# --- what the run pays out (§8, §8.2) --------------------------------------
#
# THE QUEUE ITSELF IS `DropQueue` (docs/performance-backlog.md §1). It owns the
# waiting drops, the modal in front of them and the pack that appears for the
# length of a drag off the floor; what stays here is the page's half — the two
# Godot virtuals that cannot move off a Node, the signal handlers the page
# connects by name, and the handful of small answers the queue asks the page for
# rather than reaching into its state.
#
# The forwards below are one-liners on purpose: every call site in the page and in
# `test_overworld2.gd` keeps the name it already used, so the move costs no churn
# anywhere else. Some of them have no caller left in the page and exist only for
# the tests, which is fine and is why they say so.

# WHAT THE QUEUE ASKS THE PAGE. Four questions, so the extracted class needs to
# know nothing about `Phase`, `_resolving`, or which screens are currently up —
# the page answers in its own terms and the queue just gets a yes or a no.

# The run is over, or the page has handed the board to a screen that owns it now:
# there is nothing left to ask a question on.
func drops_are_done() -> bool:
	return _phase == Phase.OVER or GameLoop2.run_over

# The board is mid-playback — a report, or a lost run's enemy turn (§3). Both hold
# the queue for the same reason: a board still moving is not a place to put a
# modal. `_end_resolve` pumps it the moment the playback lands.
func drops_are_held() -> bool:
	return _resolving

# A screen that can take loot ONTO ITSELF rather than behind itself, if one is up.
# The haul screen and an open event both have a table of their own, and a payout
# earned six inches to the left of that table belongs on it — queueing it behind a
# screen the player has not left yet would hide it until after the decision that
# earned it. Answers true when one of them took the pieces.
func offer_loot_to_open_screen(entries: Array) -> bool:
	if _post_screen != null and is_instance_valid(_post_screen) \
			and _post_screen.add_loot(entries):
		return true
	if _event_modal != null and is_instance_valid(_event_modal) \
			and _event_modal.add_loot(entries):
		return true
	return false

# What the drag pack is placed against: the board's frame, or the column it sits
# in when the page has not built the frame yet.
func drag_pack_anchor() -> Control:
	if _stage_panel != null and is_instance_valid(_stage_panel):
		return _stage_panel
	return _left_col

# The run's RNG. Rolling a drop is the queue's job; owning the stream the whole
# run rolls from is the page's, because a save restores it.
func drop_rng() -> RandomNumberGenerator:
	return _rng

# One end of the run's stream, read back off a view state. A String is the shape
# a save holds (exact through JSON); an int is the shape a capture that never left
# memory holds. A FLOAT is the shape a save written before the strings landed
# holds, and it is accepted rather than refused — its low bits are already lost,
# and a stream a little off where it was is better than one dealt from scratch.
func _rng_int(raw) -> int:
	if raw is String:
		return (raw as String).to_int()
	return int(raw)

# Repaint the board, if there is one. The queue moves pieces on and off the floor
# and has no business knowing whether the view exists yet.
#
# ONCE A FRAME, like the page's own repaints (`_on_loop_changed`). Every defeated
# body repaints the board here (DropQueue.on_enemy_defeated), and one blast or
# chain can defeat dozens in a frame: forty defeats built forty boards, and on a
# fifty-body board that is the pile of new controls that overflowed Godot's
# message queue (the play bot, 4 Dec 2026). The first repaint in a frame happens
# at once; the rest are owed to one at the frame's end.
var _board_painted_frame: int = -1
var _board_refresh_owed: bool = false

func refresh_board() -> void:
	if _board == null:
		return
	var frame: int = Engine.get_process_frames()
	if frame == _board_painted_frame:
		if not _board_refresh_owed:
			_board_refresh_owed = true
			_flush_board_refresh.call_deferred()
		return
	_board_painted_frame = frame
	_board.refresh()

func _flush_board_refresh() -> void:
	if not _board_refresh_owed:
		return
	_board_refresh_owed = false
	if _board != null and is_instance_valid(_board) and is_inside_tree():
		_board.refresh()

# THE PACK, MOUNTED FOR THE LENGTH OF A DRAG. `_notification` is a Godot virtual,
# so it stays on the Node; `NOTIFICATION_DRAG_BEGIN` reaches every Control in the
# tree the moment a drag starts anywhere in the viewport, which is the one signal
# that means "the player's hand is full".
#
# Only for a piece off the FLOOR. Dragging inside the loot window or the drop
# modal already has a pack in front of it, and a second one arriving beside the
# board would be the page answering a question nobody asked.
#
# …AND A PIECE OUT OF THE PACK THAT LANDS NOWHERE GOES ON THE GROUND (the owner,
# 15 Nov 2026). The drag's payload is held from its start, since it is gone by its
# end; a drag that no drop target took (`gui_is_drag_successful`) and that was let
# go outside every pack grid is put down (`release_pack_drag`).
var _pack_drag: Dictionary = {}

func _notification(what: int) -> void:
	# The window is closing: a rank reward still held stays on file for the next
	# session's wheel, rather than being toasted on the way out (RankRewardQueue).
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		RankRewardQueue.closing = true
	if _drops == null:
		return
	match what:
		NOTIFICATION_DRAG_BEGIN:
			var data = get_viewport().gui_get_drag_data() if get_viewport() != null else null
			if data is Dictionary and (data as Dictionary).has("floor") \
					and not full_inventory_open():
				_drops.mount_drag_pack()
			_pack_drag = (data as Dictionary).duplicate() if data is Dictionary \
				and String(data.get("kind", "")) == "loot_move" else {}
		NOTIFICATION_DRAG_END:
			_drops.unmount_drag_pack()
			var held: Dictionary = _pack_drag
			_pack_drag = {}
			if not held.is_empty() and get_viewport() != null \
					and not get_viewport().gui_is_drag_successful():
				release_pack_drag(held, get_viewport().get_mouse_position())

# A pack piece's drag let go at `at` (viewport coordinates) with no drop target
# taking it: onto the ground, unless it was let go over a pack (a missed swap is
# not a throw-away), or the page is not where the board is — a drop screen, the
# haul screen, the run over, a throw being aimed. Public so a test can drive it.
func release_pack_drag(data: Dictionary, at: Vector2) -> void:
	var index: int = int(data.get("index", -1))
	if index < 0 or _board == null or not is_instance_valid(_board) or GameLoop2.run_over:
		return
	if _drop_screen() != null \
			or (_post_screen != null and is_instance_valid(_post_screen)) or _board.is_aiming() \
			or full_inventory_open():
		return
	for g in find_children("*", "LootGrid", true, false):
		if (g as Control).is_visible_in_tree() and (g as Control).get_global_rect().grow(8).has_point(at):
			return
	if index >= GameState.loot_items.size() or not GameState.can_leave_pack(GameState.loot_items[index]):
		return
	_drops.put_down(index, _board.cell_at_screen(at), true)

# --- forwards into the queue -----------------------------------------------

# Connected by name in `_wire_signals`, so these two keep their names here.
func _on_enemy_defeated(enemy: GoalEnemyData, cell: Vector2i) -> void:
	_drops.on_enemy_defeated(enemy, cell)

func _on_loot_offered(entries: Array) -> void:
	_drops.on_loot_offered(entries)

func _on_curse_offered(_entry: Dictionary) -> void:
	_drops.on_curse_offered()

func _on_items_offered(items: Array) -> void:
	_drops.queue.append({"items": items.duplicate()})
	_drops.pump()

# The two floor gestures. Public because `FloorLoot` and `DragPackPanel` call them.
func take_floor_loot(entry: Dictionary, slot: int, cell: Vector2i) -> void:
	_drops.take_floor_loot(entry, slot, cell)

func bin_floor_loot(cell: Vector2i) -> void:
	_drops.bin_floor_loot(cell)

# A bag dragged off the floor onto the pack's edge. Public for the Full Inventory,
# whose pack takes floor pieces as the drag pack does.
func take_floor_bag(entry: Dictionary, origin: Vector2i, rot: int, cell: Vector2i) -> void:
	_drops.take_floor_bag(entry, origin, rot, cell)

# Whether the Full Inventory is open: it has its own pack and its own floor, so a
# drag on it neither raises the drag pack nor drops a piece on the hidden board.
func full_inventory_open() -> bool:
	return _full_inventory != null and is_instance_valid(_full_inventory) \
		and not _full_inventory.is_queued_for_deletion()

# A piece out of the pack, put down on a free square (§8.2). Public because the
# board's signal lands here and the tests drive it directly.
func put_loot_down(index: int, cell: Vector2i) -> void:
	_drops.put_down(index, cell)

func _queue_report_chests(beaten: bool) -> void:
	_drops.queue_report_chests(beaten)

func _queue_loot_drop() -> void:
	_drops.queue_loot_drop()

func _pump_drops() -> void:
	_drops.pump()

func _roll_chest(from_boss: bool, count: int) -> Array:
	return _drops.roll_chest(from_boss, count)

func _drop_items(drop: Dictionary) -> Array:
	return _drops.drop_items(drop)

# TAKING ONE RELIC, wherever the chest was asked about — the post-combat screen
# holds its chests itself, off the queue, and calls this directly so a relic taken
# there is granted, logged and announced identically.
func collect_drop_item(item: ItemData) -> void:
	_drops.collect_drop_item(item)

func skip_drop_items(items: Array) -> void:
	_drops.skip_drop_items(items)

# What the player kept off a payout, written down — the public name the
# post-combat screen's embedded payout reports through, so it takes exactly the
# path the standalone modal does.
func note_loot_taken(taken: Array) -> void:
	_drops.note_taken(taken)

# No caller left in the page: these four are here for `test_overworld2.gd`, which
# drives the queue directly to get at cases the run only reaches by luck.
func _mount_drag_pack() -> void:
	_drops.mount_drag_pack()

func _place_drag_pack() -> void:
	_drops.place_drag_pack()

func _floor_loot(held: Dictionary) -> Dictionary:
	return _drops.floor_loot(held)

func _open_next_drop() -> void:
	_drops.open_next()

func _collect_drop(drop: Dictionary, chosen: ItemData = null) -> void:
	_drops.collect_drop(drop, chosen)

func _note_loot_taken(taken: Array) -> void:
	_drops.note_taken(taken)


func _result_text(res: Dictionary) -> String:
	var parts: Array = []
	if int(res.get("drops", 0)) > 0:
		parts.append(Plural.count(int(res["drops"]), "drop"))
	if int(res.get("damage_taken", 0)) > 0:
		parts.append("took %d damage" % int(res["damage_taken"]))
	if int(res.get("blocked", 0)) > 0:
		parts.append("shields absorbed %d" % int(res["blocked"]))
	if int(res.get("attempts", 0)) > 0:
		parts.append(Plural.count(int(res["attempts"]), "attempt"))
	# Shields belong to the game that granted them; say so when some went unused.
	if int(res.get("shields_expired", 0)) > 0:
		parts.append("%s expired" % GameState.temp_shields_text(
			int(res["shields_expired"])))
	if parts.is_empty():
		parts.append("no effect")
	return "[i]Last game: %s.[/i]" % ", ".join(parts)

func _on_run_lost() -> void:
	_phase = Phase.OVER
	# No haul screen follows, so no wheel: a held rank reward is toasted now.
	RankRewardQueue.release()
	_drop_queue.clear()
	SaveSystem.clear_autosave()
	_show_banner("💀  Run lost — Health reached 0.", Color(0.9, 0.3, 0.25))
	_queue_run_over(false)

# THE COLLAPSE ON DEMAND, for the dev panel (docs/fracture-design.md §9): the
# same turnaround and the same screen an Amulet win on Fracture 10 gives, from
# wherever the run is standing, without having to walk there.
func begin_collapse_now() -> void:
	if GameState.carrying_amulet or GameLoop2.run_over:
		return
	var changes: Array = GameLoop2.begin_collapse()
	_phase = Phase.SELECT
	_chosen = {}
	_build_choices()
	_refresh()
	CollapseScreen.open(self, changes, _walked_road(), home_path())

# The road walked, each node once in the order first reached, from the start.
func _walked_road() -> Array:
	var out: Array = []
	for id in GameState.walked_path():
		if not out.has(id):
			out.append(id)
	return out

# THE WAY HOME (§7.2): an optimal path from where the run stands to the start,
# start first. Read off the distances to the start over the map as it stands (no
# step through a bashed game, like every route the run shows), stepping to a
# neighbour one closer each time — ties broken by id, so it is the same path
# every time it is drawn.
func home_path() -> Array:
	var home: StringName = GameState.start_game_id
	var here: StringName = GameState.current_game_id
	var dist: Dictionary = RunGraph.open_distances(home, here)
	if home == &"" or not dist.has(here):
		return [home] if home != &"" else []
	var path: Array = [here]
	var at: StringName = here
	while at != home:
		var nbrs: Array = RunGraph.neighbors(at)
		nbrs.sort()
		var next: StringName = &""
		for n in nbrs:
			if dist.has(n) and int(dist[n]) == int(dist[at]) - 1:
				next = n
				break
		if next == &"":
			break
		path.append(next)
		at = next
	path.reverse()
	return path

# FRACTURE 10: HOME (docs/fracture-design.md §7.1). Arriving at the start with
# the Amulet in hand wins the run — arriving is enough, the start is not played
# again. Asked by every way the run moves (a card, a Dash, a teleport, a travel),
# so there is no way onto the start that does not end it. True when it did.
func _arrive_home_if_due(dest: StringName) -> bool:
	if not GameState.carrying_amulet or dest == &"" \
			or dest != GameState.start_game_id or GameLoop2.run_over:
		return false
	_dismiss_choice_modal()
	_dismiss_route_map()
	_leave_node()
	GameState.set_current_game(dest)
	_chosen = {}
	GameLog.add("Home, with the Amulet.", Fracture.COLOR)
	GameStats.record_collapse_win(GameState.amulet_game_id, GameState.character_id)
	GameLoop2.clear_amulet()
	return true

func _on_run_won() -> void:
	_phase = Phase.OVER
	# No haul screen follows, so no wheel: a held rank reward is toasted now.
	RankRewardQueue.release()
	_drop_queue.clear()
	SaveSystem.clear_autosave()
	if GameState.carrying_amulet:
		_show_banner("🏆  You carried the Amulet home — you win!", Color(0.95, 0.8, 0.2))
		_queue_run_over(true)
		return
	_show_banner("🏆  You cleared the Amulet — you win!", Color(0.95, 0.8, 0.2))
	_queue_run_over(true)

# --- the end of the run ----------------------------------------------------
#
# A run that ends has an END SCREEN (RunOverScreen): the verdict, the run in
# numbers, and the road it walked. The banner stays as the line on the page
# behind it, so dismissing the screen leaves a finished run that still says so.
#
# The screen waits for the board when the run ended DURING a resolve — the blow
# that killed you is the last thing worth watching, and it plays before the
# verdict lands on top of it.

func _queue_run_over(did_win: bool) -> void:
	if _run_over_screen != null and is_instance_valid(_run_over_screen):
		return
	_run_over_won = did_win
	if _resolving:
		_run_over_pending = true
		return
	if not did_win:
		_hold_death()
		return
	_show_run_over()

# A DEATH OUTSIDE A GAME REPORT WAITS TO BE SEEN (the owner, 31 Oct 2026). A
# report's death has its beat already — the board plays the blow back and the
# verdict waits on `_resolving`. Everything else (a potion, a pill off the haul,
# an event's bill, a curse) used to raise the end screen on the frame Health hit
# 0, over whatever did it. Now:
#
#   * a piece used from the pack: its use screen IS the account of what it did,
#     so it is told it was fatal (LootUseModal.mark_fatal: a death line, and its
#     button reads Continue) and the verdict waits for that screen to close;
#   * anything else: the death card (DeathCard.gd) — Health 0 and the log's last
#     lines, over the page left exactly as the fatal moment left it — and its
#     Continue raises the verdict.
const DEATH_CARD_SCRIPT := "res://scripts/redesign2/DeathCard.gd"
var _death_card: Control = null

func _hold_death() -> void:
	if _death_card != null and is_instance_valid(_death_card):
		return
	if not is_inside_tree():
		return
	_refresh()
	for m in get_tree().get_nodes_in_group(LOOT_USE_MODAL_GROUP):
		if is_instance_valid(m) and m.has_method("mark_fatal") and not m.is_queued_for_deletion():
			m.mark_fatal()
			if not m.finished.is_connected(_on_fatal_use_closed):
				m.finished.connect(_on_fatal_use_closed, CONNECT_ONE_SHOT)
			return
	_death_card = load(DEATH_CARD_SCRIPT).open(self, load(DEATH_CARD_SCRIPT).recent_lines())
	_death_card.continued.connect(_on_death_card_continued)

const LOOT_USE_MODAL_GROUP := &"loot_use_modal"

func _on_fatal_use_closed() -> void:
	if not GameLoop2.run_over or GameLoop2.won:
		return
	_show_run_over()

func _on_death_card_continued() -> void:
	_death_card = null
	_show_run_over()

func _show_run_over() -> void:
	if _death_card != null and is_instance_valid(_death_card):
		_death_card.close()
	_death_card = null
	# Nothing left to spend it on, and nothing under the board to scroll to.
	_leave_node()
	# An event can now be the thing that KILLS you (a Health cost taken on the
	# last point of it), and it is still standing open over the board when it
	# does. Dismissed rather than closed: closing an event runs the chain that
	# follows one — refresh, autosave, the node's shop — and the run it belonged
	# to is over.
	if _event_modal != null and is_instance_valid(_event_modal):
		_event_modal.dismiss()
	_event_modal = null
	# The haul screen goes the same way, and for the same reason: a pill taken off
	# the table there can be the thing that kills you (Bad Trip on the last point
	# of Health), and abandoning it rather than dismissing it stops the way out of
	# a finished run resuming its event chain from under the verdict.
	_dismiss_post_game()
	# And a piece's use screen opened as the run died: the verdict has waited for
	# the one that killed it (_hold_death), and any other belongs to no run now.
	_dismiss_uses()
	if not is_inside_tree():
		return
	if _run_over_screen != null and is_instance_valid(_run_over_screen):
		return
	var screen = load(RUN_OVER_SCREEN_SCRIPT).open(self, _run_over_won)
	_run_over_screen = screen
	screen.restart_requested.connect(func(): start_run())
	screen.menu_requested.connect(func():
		get_tree().change_scene_to_file("res://scenes/menu/MainMenu.tscn"))
	screen.finished.connect(func(): _run_over_screen = null)

# The end screen, while one is up — so a run can't stack two of them, and so a
# fresh run clears the old verdict off the page.
func _dismiss_run_over() -> void:
	_run_over_pending = false
	if _death_card != null and is_instance_valid(_death_card):
		_death_card.close()
	_death_card = null
	if _run_over_screen != null and is_instance_valid(_run_over_screen):
		_run_over_screen._close()
	_run_over_screen = null

# The offered-game popup, taken off the wall for a reset. It is a card ABOUT a
# card on a table that is about to be thrown away, so a run ending or restarting
# under it leaves it describing a game that is no longer on offer — `New run` with
# a card open used to drop a fresh run behind a popup for the old one's offering.
func _dismiss_choice_modal() -> void:
	if _choice_modal != null and is_instance_valid(_choice_modal):
		_choice_modal._close()
	_choice_modal = null

# THE RUN OWNS WHAT IT OPENS. `_open_route_map` used to build the window (and the
# chart under it, when there is one), hand it to its caller and keep no reference
# — so nothing in the run could close the map again. It is the only screen the
# overworld raises that it could not take back, which meant it outlived the state
# it was drawn from: the ladder is routed from where the run stands, and the run
# can move underneath it (a report resolving, a scroll, a new run off the menu).
#
# Held here and closed wherever the road changes, so the map on screen is always a
# map of the run on screen.
func _dismiss_route_map() -> void:
	if _route_atlas != null and is_instance_valid(_route_atlas):
		_route_atlas.queue_free()
	_route_atlas = null
	if _route_map != null and is_instance_valid(_route_map):
		_route_map._finish()
	_route_map = null

func _show_banner(text: String, color: Color) -> void:
	_banner.text = text
	Cosmetics.apply_glyph(_banner)   # a worn difficulty icon in place of the 🏆
	_banner.add_theme_color_override("font_color", color)
	_banner.show()
	# The run is over: the offering and the report step are done with, and the board
	# drops to the page bottom showing the field the run ended on.
	_refresh_stage()
	_refresh_attempts()
	# The run is over, so anything still waiting to be asked about goes with it.
	_drop_queue.clear()

# --- UI construction ------------------------------------------------------

func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.shared()
	# The board's height budget is static (there is only ever one board), so a
	# screen that opens with nothing under the board has to say so — otherwise a
	# previous run's shop would leave every later board fitted for a column it is
	# no longer sharing.
	BattlefieldView.set_sharing_column(false)
	# …and no cap from the last page's room: this page measures its own.
	BattlefieldView.set_height_cap(-1)
	add_child(UITheme.bat_backdrop())
	# The page is taller than a screen (HUD, choices, play panel, battlefield, log),
	# so host it in a ScrollContainer — everything stays reachable and the battlefield
	# no longer falls off the bottom on short displays.
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_left = 16
	scroll.offset_top = 16
	scroll.offset_right = -16
	scroll.offset_bottom = -16
	# SHOW_NEVER, not AUTO and not DISABLED. The page is laid out to fit its width
	# — the board fits itself to a budget, the bars flow — so a horizontal bar
	# under the whole page is never the answer to anything: it is a strip of
	# chrome that turns up when a layout hiccups (a canvas that has not settled
	# into the window's aspect yet is the one that started this) and then sits
	# there for the rest of the run. DISABLED would be the wrong cure, because it
	# CLIPS instead of clamping and a board hanging off the right edge with no way
	# to reach it is worse than the bar. SHOW_NEVER keeps the axis scrollable — by
	# wheel, by drag, by code — and simply never draws the bar.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	# The vertical bar stays AUTO: the page is made to fit (the checklist by
	# _fit_checklist, the board by _fit_board_to_room), and a bar that does turn
	# up is the honest sign that something no longer does.
	add_child(scroll)
	_scroll = scroll
	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	scroll.add_child(root)

	# The header is the title and ONE button. Map / Save / New run / Menu were four
	# buttons across the top, and only one of them is ever pressed mid-decision:
	# the Map, which belongs with the offering it is a map OF (see _select_head).
	# The other three are run admin, and run admin folds into the menu it was
	# already sitting next to.
	# HEALTH, TITLE, MENU — in that order, and health is first for a reason. It
	# used to live only on the battlefield, beside the hero, which meant the one
	# number that ends the run was off-screen whenever anything was mounted over
	# the board: a chest, an event, a reward screen. It is the top-left corner of
	# the page now and it never moves. The title gives up the left edge for it and
	# takes the centre.
	# …and between the health and the menu, THE ROAD YOU HAVE WALKED — the same
	# cover-and-arrow strip the end-of-run screen draws, at the top of the page for
	# the whole run rather than once it is over. It is the one picture of the run as
	# a JOURNEY: the checklist says what you owe, the board says what is chasing
	# you, the route ladder says where you could go — and none of them said where
	# you have been. That is the thing a roguelike run is, and it was only ever
	# shown on the screen that tells you it has finished.
	#
	# The title gives up the centre for it and takes the right, which is also the
	# honest ranking: the title is decoration, and the strip is state.
	#
	# AND IT NEVER LEAVES THE SCREEN. The header used to be the first row of the
	# page inside the ScrollContainer, which meant the two numbers that end the run
	# scrolled away the moment the player looked at the bottom of a tall board —
	# and disappeared entirely behind every modal the run raises, which is where
	# Health is most worth reading (an event that offers you a gamble is a decision
	# about the health bar you cannot see). So it is mounted on a CanvasLayer of its
	# own, above the gameplay modals (event 123, choice 124, map 130) and below the
	# screens that REPLACE the run rather than sit over it (atlas 140, the verdict
	# 150). The page below is inset by exactly its height (_fit_page_under_header),
	# so nothing is ever hidden underneath it.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	# WHO the Health belongs to, immediately left of it. The board grew the full
	# character portrait at its head (BattlefieldView._hero_texture), and that is the
	# right place for the figure — but the board is one panel among several, and it
	# is covered by every modal the run raises, so for most of a run the header was
	# the only thing on screen and it never said whose run this was. The icon is the
	# token art, which is exactly what a 22px chip wants, and it rides the header for
	# the same reason Health does: nothing can put it out of sight.
	header.add_child(_build_character_chip())
	header.add_child(_build_health_chip())
	header.add_child(_build_gold_chip())
	# The shop bar is not here any more: it stands in the board's DIFFICULTY strip
	# (see where `_board` is built), and the way into a shop is the offering's 🛒.
	_route_strip = HBoxContainer.new()
	_route_strip.add_theme_constant_override("separation", UITheme.GAP_NONE)
	_route_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_route_strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_route_strip.clip_contents = true
	header.add_child(_route_strip)
	# NO TITLE. The bar carried "Roguelike-like" in 20px gold between the road
	# walked and the buttons — about 180px of the one row in the game that never
	# leaves the screen, spent telling the player which game they have open. It had
	# already been moved once, out of the left corner to make room for Health, with
	# the note that this "is also the honest ranking of the two"; this is the end of
	# that same argument. The road strip is EXPAND_FILL, so it takes the width
	# without anything else moving — and it is the thing that wanted it, being
	# clipped and ellipsised past STRIP_MAX_STOPS.
	#
	# A gap instead, so the strip's last cover does not run into the buttons.
	var head_gap := Control.new()
	head_gap.custom_minimum_size = Vector2(UITheme.GAP_SECTION, 0)
	head_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(head_gap)
	# THE MAP, immediately left of the menu. There is a Map button on the offering
	# panel already, and it stays there — it is the one the mouse is nearest when a
	# routing decision is actually open. What it could not do is answer the question
	# from INSIDE a game: the offering panel is put away the moment you commit
	# (Phase.PLAYING), and with it went the only way to look at the road while
	# standing on the board — which is exactly when "where does this game leave me"
	# is worth asking, because the answer decides whether to keep grinding it or
	# take the door out. On the header it rides the same layer Health does, so no
	# modal and no scroll position can put it away.
	# The radio leads the three: History and the Map are a pair about the run,
	# and the Map sits against the Menu, so the one about the music stands apart.
	header.add_child(_build_radio_button())
	header.add_child(_build_history_button())
	header.add_child(_build_map_button())
	header.add_child(_build_menu_button())
	_header = header
	_mount_header(header)

	_banner = Label.new()
	_banner.add_theme_font_size_override("font_size", UITheme.FONT_TITLE_LG)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.hide()
	root.add_child(_banner)

	# THE STAGE, in two columns. LEFT is the run's paperwork, top to bottom in the
	# order it's read: the OFFERING (which game next) above the CHECKLIST (what to
	# tick while that game is open). RIGHT is the BOARD with the PACK under it —
	# the things you look at rather than drive.
	#
	# The offering used to sit full-width ABOVE the pair, which meant the board was
	# a scroll away from the cards being chosen between; the two halves of the same
	# decision — "where do I go" and "what is closing in on me" — were never on
	# screen together. Stacked into the left column they are, at the cost of the
	# covers being drawn half-size (OfferingCards.COVER_SIZE).
	var main_row := HBoxContainer.new()
	main_row.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	root.add_child(main_row)

	# Left column: takes the room the board doesn't need.
	#
	# IT IS THE COLUMN THAT DECIDES WHETHER THE PAGE FITS, and by a margin that was
	# too thin to survive the run's own content. With three machines mounted under
	# the board the right column measures 594px of the 625 a 720p window leaves and
	# the left measured 616 — nine pixels of budget, against a column whose height
	# rides on how the offering's names and the checklist's goal lines happen to
	# wrap for the games this run rolled. One extra wrapped line anywhere in it put
	# the whole overworld behind a scrollbar, which is why
	# `test_the_page_still_fits_the_window_with_machines_standing_on_it` failed on
	# some seeds and passed on others.
	#
	# So the column gets ~26px back, all of it out of CHROME rather than out of
	# anything it says: 4px off each of the two panels' padding (which also gives
	# their text more width to wrap in, so there are fewer wrapped lines to pay
	# for), 2px off the gap between them, and 2px off each of the four gaps inside
	# the select panel. Nothing was cut; the page just stopped spending a third of
	# its budget on air.
	_left_col = VBoxContainer.new()
	_left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_left_col.add_theme_constant_override("separation", UITheme.GAP)
	_left_col.custom_minimum_size.x = LEFT_FLOOR
	main_row.add_child(_left_col)

	# Everything that belongs to CHOOSING a game, in one box the phase toggles: the
	# offering and its verbs are irrelevant once you've committed to a game, and the
	# room they free goes to the checklist that replaces them.
	var select_panel := PanelContainer.new()
	select_panel.add_theme_stylebox_override("panel",
		UITheme.panel_box(UITheme.PANEL, UITheme.ACCENT.lerp(UITheme.BORDER, 0.5), 12, 8, 1))
	_select_box = VBoxContainer.new()
	_select_box.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	select_panel.add_child(_select_box)
	_select_box.set_meta("wrap", select_panel)
	_left_col.add_child(select_panel)

	# The offering's heading, with the MAP on the other end of it. The map is the
	# whole road this panel is choosing the next step of, so it belongs to the
	# panel rather than to the page's title bar — and a button here is one the
	# mouse is already near when the question comes up.
	# CENTRED ON THE PANEL, not on what the button leaves of it — and never
	# squeezed by the button. The title and the button are laid OVER each other
	# across the whole line (a MarginContainer stacks its children), so the title
	# is centred on the panel with nothing to pad it out; where the line is too
	# short for that, the title steps left of the button instead (_fit_select_head).
	# It used to be a pad as wide as the button, the title, then the button, in a
	# row: a wide board leaves this column at its minimum, which that row set, and
	# the test bot photographed "Choose a Game" squeezed to 1px, a letter a line
	# (session VF, 10 Dec 2026).
	# (The shop's button stood in the pad until 12 Nov 2026; it is at the foot of
	# the panel now, see `SelectFoot`.)
	var select_head_row := MarginContainer.new()
	select_head_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select_head = _section("Choose a Game")
	_select_head.add_theme_font_size_override("font_size", UITheme.FONT_TITLE_LG)
	_select_head.add_theme_color_override("font_color", UITheme.GOLD)
	_select_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_select_head.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_select_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# WRAPPED, and it matters more than a heading usually does. A Label that does
	# not wrap reports its whole text as its MINIMUM width, and the detour's
	# stay-or-return question is a whole sentence: one of those once set the left
	# column's minimum at ~900px by itself and pushed the board off the canvas.
	# Its floor is its longest word instead (_fit_select_head).
	_select_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_select_head_box = MarginContainer.new()
	_select_head_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select_head_box.add_child(_select_head)
	select_head_row.add_child(_select_head_box)
	var btn_line := HBoxContainer.new()
	btn_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lead := Control.new()
	lead.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lead.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_line.add_child(lead)
	var map_btn := HoverButton.new()
	map_btn.text = "→  Optimal Path"
	map_btn.tooltip_text = "The shortest road from here to the Amulet, rung by rung."
	map_btn.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	map_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	map_btn.pressed.connect(_on_select_head_btn)
	btn_line.add_child(map_btn)
	select_head_row.add_child(btn_line)
	_select_head_btn = map_btn
	select_head_row.resized.connect(_fit_select_head)
	map_btn.resized.connect(_fit_select_head)
	_select_box.add_child(select_head_row)
	# Controls row (Dash) — populated per refresh.
	_controls_row = HBoxContainer.new()
	_controls_row.add_theme_constant_override("separation", UITheme.GAP)
	_select_box.add_child(_controls_row)
	# The Dash panel's search / filter / sort bar, on a row of its own BELOW the
	# controls: it is only ever populated in dash mode, and its widgets are built
	# once per Dash rather than on every refresh — a LineEdit rebuilt under the
	# player mid-word loses both the focus and the caret (see DashFilterBar).
	_dash.mount(_select_box)
	_choices_row = HFlowContainer.new()
	_choices_row.add_theme_constant_override("h_separation", UITheme.GAP_LOOSE)
	_choices_row.add_theme_constant_override("v_separation", UITheme.GAP_WIDE)
	_select_box.add_child(_choices_row)

	# Hover preview: the enemy's PORTRAIT and one line about it, side by side.
	#
	# It was a framed panel with 64px art and two lines of goal text (84px of page),
	# then it was a bare line with no art at all — and the line alone lost the thing
	# a hover is actually fastest at. A player recognises a body by its picture long
	# before they read its name, and the picture is what says "I have fought that
	# before" while the cursor is still moving.
	#
	# So the art is back, BESIDE the line and sized BY it (see OfferingCards.HOVER_ART):
	# the row
	# is the same 22px it was with no art on it, and the page's 720p budget doesn't
	# move by a pixel. The row also keeps that height whether or not anything is
	# hovered, so running the cursor along the offering never reflows the column
	# underneath.
	var hover_row := HBoxContainer.new()
	hover_row.add_theme_constant_override("separation", UITheme.GAP)
	_preview_art = TextureRect.new()
	# Width only. The height comes from the row — SIZE_FILL against a line whose
	# floor the label sets — and EXPAND_IGNORE_SIZE stops the texture's own
	# dimensions from claiming any of it.
	_preview_art.custom_minimum_size = Vector2(OfferingCards.HOVER_ART, 0)
	_preview_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview_art.size_flags_vertical = Control.SIZE_FILL
	_preview_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# HIDDEN, not merely empty: an untextured TextureRect still claims its width and
	# would indent the idle line away from the left edge.
	_preview_art.visible = false
	hover_row.add_child(_preview_art)
	_preview = _panel_label()
	_preview.custom_minimum_size = Vector2(0, 22)
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hover_row.add_child(_preview)
	_select_box.add_child(hover_row)
	_hover_row = hover_row
	# Built here rather than in _ready: it fills these three, so it cannot exist
	# before they do.
	_offering = OfferingCards.new(self, _choices_row, _preview, _preview_art)

	# The choosing charges, at the foot of the panel they're spent in. They used to
	# be four numbers in the middle of a twelve-number HUD strip at the top of the
	# page — a Bash charge is only ever spent on a card in this box, and this is
	# where it should be readable from.
	_select_stats = HFlowContainer.new()
	_select_stats.add_theme_constant_override("h_separation", UITheme.GAP_SNUG)
	_select_stats.add_theme_constant_override("v_separation", UITheme.GAP_TIGHT)
	# …AND THE SHOP'S BUTTON AT THE OTHER END OF THE SAME ROW: the panel's bottom
	# right (the owner, 12 Nov 2026: "in a more visible space, on the bottom right
	# of the game choice screen"). It stood on the left of the heading, where it
	# was one of three things on a title line; down here it is the only thing on
	# its side, big and green, beside the charges the same decision spends.
	var foot := HBoxContainer.new()
	foot.name = "SelectFoot"
	foot.add_theme_constant_override("separation", UITheme.GAP)
	_select_stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_select_stats.size_flags_vertical = Control.SIZE_SHRINK_END
	foot.add_child(_select_stats)
	_shop_btn = _build_shop_button()
	_shop_btn.size_flags_vertical = Control.SIZE_SHRINK_END
	foot.add_child(_shop_btn)
	_select_box.add_child(foot)

	_report_panel = PanelContainer.new()
	_report_panel.add_theme_stylebox_override("panel",
		UITheme.panel_box(UITheme.PANEL, UITheme.ACCENT.lerp(UITheme.BORDER, 0.5), 12, 8, 1))
	_left_col.add_child(_report_panel)
	_play_panel = VBoxContainer.new()
	_play_panel.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	_report_panel.add_child(_play_panel)

	# Right column: the pack, then the board under it. Shrink-wrapped to the
	# board's real width so the checklist gets everything else.
	_right_col = VBoxContainer.new()
	_right_col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_right_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_right_col.add_theme_constant_override("separation", UITheme.GAP)
	main_row.add_child(_right_col)

	# What you're carrying, in a strip ABOVE the field it gets spent on. It used to
	# sit under the board, which on a 7x7 grid is a screen and a half down the page:
	# the items were out of sight at exactly the moment the board was telling you
	# how much trouble you were in. As a strip it is only as tall as the rows of
	# tokens it needs (see _refresh_items), so the board keeps the room.
	_inv_wrap = PanelContainer.new()
	# MARGIN 6, not the 8 the other panels use, and GAP_HAIR (2) rather than 4. The
	# loot bar at the foot of this panel (below) is a row the panel did not used to
	# have, and the page it lives on is fitted to a 720p canvas with about five
	# pixels to spare — so the row is paid for out of this panel's own padding
	# rather than out of the board's height. Every one of these numbers is load
	# bearing: test_the_page_still_fits_the_window_* fails at +2.
	_inv_wrap.add_theme_stylebox_override("panel", UITheme.panel_box(UITheme.PANEL, UITheme.BORDER, 10, 6, 1))
	_inv_wrap.size_flags_horizontal = Control.SIZE_FILL
	var inv_box := VBoxContainer.new()
	inv_box.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	_inv_wrap.add_child(inv_box)
	# NO HEADING. It used to carry a "🎒  Inventory" line, and a strip of relics
	# and scrolls in a bordered panel does not need to be told what it is — the
	# tokens are the label. That row is also the page's whole margin: the overworld
	# is fitted to a 720p window and, with the heading on, the pack panel alone put
	# it a pixel OVER (626 of 625) before a shop was even mounted under the board.
	#
	# THE STRIP IS THE RELICS AGAIN. Scrolls rode it for as long as a scroll or two
	# was all the loot there was; pills doubled the kinds and the per-game drop made
	# carrying nine ordinary, and nine more tiles in here is a second inventory
	# pretending to be a strip. Loot lives in its own window now (§4.3) — opened by
	# the toggle on the same row, so it is one click from the relics rather than a
	# panel that is always in the way.
	var strip_row := HBoxContainer.new()
	strip_row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	inv_box.add_child(strip_row)
	_items_box = HFlowContainer.new()
	_items_box.add_theme_constant_override("h_separation", UITheme.GAP_TIGHT)
	_items_box.add_theme_constant_override("v_separation", UITheme.GAP_TIGHT)
	_items_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip_row.add_child(_items_box)
	_pack = PackStrip.new(self, _items_box)
	#
	# THE LOOT INVENTORY, SMALL, AT THE RIGHT OF THE SAME ROW (the owner, 11 Nov
	# 2026): the panel is split into the item inventory and a thumbnail of the
	# pack, instead of the purple "Loot" bar that was this panel's foot. Clicking
	# the thumbnail opens the loot window; the button beside it opens the full
	# inventory. The bar's row is given back to the page.
	_loot_toggle_box = HBoxContainer.new()
	_loot_toggle_box.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	_loot_toggle_box.size_flags_horizontal = Control.SIZE_SHRINK_END
	_loot_toggle_box.size_flags_vertical = Control.SIZE_SHRINK_END
	strip_row.add_child(_loot_toggle_box)
	_loot_window = LootWindow.new(self, _loot_toggle_box)
	_right_col.add_child(_inv_wrap)

	_stage_panel = PanelContainer.new()
	_stage_panel.add_theme_stylebox_override("panel",
		UITheme.panel_box(UITheme.PANEL, UITheme.ACCENT.lerp(UITheme.BORDER, 0.5), 12, 12, 1))
	_stage_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_right_col.add_child(_stage_panel)
	var stage_box := VBoxContainer.new()
	stage_box.add_theme_constant_override("separation", UITheme.GAP)
	_stage_panel.add_child(stage_box)

	# NO HEADER ROW OVER THE BOARD. There was a Tier / Push / Bombs row here once
	# and then a one-line summary of the field ("Battlefield — 2 closing in, …"),
	# and both were the page reading the board back to itself: the pressure bar
	# ends in "▦ 4×4 · Low", the buttons under the portrait are literally "➠ 1" and
	# "✸ 3", and the bodies closing in are drawn as bodies, on squares,
	# with their reach on them. The board is the summary.
	_board = BattlefieldView.new()
	_board.push_requested.connect(push_follower)
	_board.frozen_push_requested.connect(push_frozen)
	_board.bomb_requested.connect(bomb_follower)
	_board.bomb_cell_requested.connect(bomb_cell)
	_board.item_aimed.connect(_on_item_aimed)
	_board.item_aimed_at_cell.connect(_on_item_aimed_at_cell)
	_board.loot_thrown_at_cell.connect(_on_loot_thrown_at_cell)
	_board.loot_throw_cancelled.connect(_on_loot_throw_cancelled)
	_board.loot_put_down.connect(put_loot_down)
	_board.enemy_inspected.connect(_show_enemy_info)
	_board.location_requested.connect(show_location)
	_board.shop_bar = _build_shop_bar_chip()
	# The board points back at the checklist: hovering a body lights the goal row
	# written about it (_bind_row_to_body).
	_board.enemy_hovered.connect(_on_enemy_hovered)
	stage_box.add_child(_board)


	# --- the report checklist (left column, shown while a game is in play) ----

	# One tight row: the game's cover and what you are doing with it.
	#
	# THE ENEMY'S PORTRAIT IS NOT ON IT. There used to be a second 72px frame here
	# holding the art of "this game's enemy", drawn beside the box art as if the
	# two were a pair. They are not a pair and never were a fact about the game:
	# the body that walked on when you took this card is a follower like every
	# other from the moment it lands (GameLoop2.arrivals), and it is already drawn
	# where every other body is — on the board, to the right. Showing it here said
	# the game owned it.
	#
	# THE COVER AND THE TWO VERBS ARE ONE ROW, art on the left and the buttons
	# beside it. They were a stack — cover, then the line, then the Play button,
	# then the attempt strip, each of them full width — which is four bands of the
	# panel spent on two buttons and a picture, above a checklist that is the
	# reason the panel exists and was being pushed off the bottom of it on any game
	# carrying more than a few bodies.
	#
	# Beside the art they cost the panel the HEIGHT OF THE COVER and nothing more:
	# the cover was always the tallest thing in the block, and the column next to it
	# was empty space. Everything that height buys goes to the checklist.
	_np_box = VBoxContainer.new()
	var np_box := _np_box
	np_box.add_theme_constant_override("separation", UITheme.GAP)
	# PLAY IS THE TOP OF THE PANEL (the owner, 12 Nov 2026: "move the play button
	# to the top and make more room for the checklist"). It was the second of three
	# things stacked beside a 150px cover, and the cover's height was the block's.
	# Now the button runs the panel's width on a line of its own, and under it the
	# cover is drawn at the height of the one strip left beside it (Lost a run) —
	# about 40px less for the block, all of which the checklist gets.
	# Launch-the-real-game row (populated per game — only games with a launch
	# target get a button).
	_launch_row = HBoxContainer.new()
	_launch_row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	np_box.add_child(head_row)
	_now_playing_cover = TextureRect.new()
	_now_playing_cover.custom_minimum_size = OfferingCards.COVER_SIZE * NOW_PLAYING_COVER_SCALE
	_now_playing_cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_now_playing_cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var cover_frame := PanelContainer.new()
	cover_frame.add_theme_stylebox_override("panel", UITheme.flat(UITheme.BG, 6, 4, 1, UITheme.BORDER))
	# TOP-ALIGNED, not centred: the column beside it starts at the top, and a cover
	# floating in the middle of two buttons reads as neither of them being about it.
	cover_frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cover_frame.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cover_frame.add_child(_now_playing_cover)
	head_row.add_child(cover_frame)
	# THE COVER IS A DOOR TO THE ROUTE (owner, 5 Nov 2026): clicking the game you
	# are playing opens the optimal path from it — the same window the offering's
	# `→ Optimal Path` opens — so "where does this lead" is one click mid-game too.
	cover_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_now_playing_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover_frame.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	cover_frame.tooltip_text = "Click for the optimal path from here to the Amulet"
	cover_frame.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed \
				and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			cover_frame.accept_event()
			open_optimal_path())

	# What you are doing with the game, and the two things you press while you do
	# it: OPEN it, and — every time it beats you — say so.
	var verbs := VBoxContainer.new()
	verbs.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	verbs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	verbs.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head_row.add_child(verbs)
	# PLAY BESIDE THE COVER (the owner, 18 Nov 2026), at the top of the column of
	# what you are doing with the game.
	_launch_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	verbs.add_child(_launch_row)
	_now_playing = _panel_label()
	_now_playing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	verbs.add_child(_now_playing)

	# THE SPLIT STRIP (RunTimer). The overlay is where the clock is FOR — a stream
	# wants a speedrun timer — but a number that only exists inside OBS is a number
	# the player has to alt-tab to read, and it is their own evening it is counting.
	# OFF THE PAGE FOR NOW (`timer_on_page`): built, so turning it back on is one
	# flag, and kept hidden by _refresh_split_panel.
	_split_panel = _build_split_strip()
	verbs.add_child(_split_panel)

	# The attempt tracker (§3) — the thing you press between runs of the real game.
	# LOST A RUN STANDS BESIDE COMPLETED GAME now (the owner, 18 Nov 2026): the
	# two outcomes you report, side by side at the foot of the checklist, with
	# Escape under them. The strip is built here and mounted in _report_row below;
	# its count of lost runs stays up here, beside the cover, as a fact about it.
	_attempt_wrap = _build_attempt_strip()
	_attempt_count.get_parent().remove_child(_attempt_count)
	_attempt_count.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	verbs.add_child(_attempt_count)
	_play_panel.add_child(np_box)

	# Verification checklist (populated per game): the main goal, the character's
	# level-up challenge, and any following enemy whose goal you also cleared. Tick
	# what you did, then press the single Completed Game button below.
	_verify_box = ChecklistFlow.new()
	_verify_box.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	_verify_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# IN ITS OWN SCROLL, CAPPED TO THE ROOM THE PAGE HAS LEFT (_fit_checklist).
	# Every body standing adds a row of ~51px, and the stack has no upper bound —
	# §19.5's end-of-game spawns make a crowded board the ordinary case — so an
	# uncapped checklist pushed the whole page past the window at four bodies.
	#
	# HORIZONTAL SCROLLING IS DISABLED, AND THAT IS THE LOAD-BEARING LINE. It is
	# what makes the scroll hand the box its OWN width; left on AUTO, the box is
	# laid out at its minimum width, every autowrapped goal wraps a word a line,
	# and the height the cap is computed from is nonsense — an earlier attempt at
	# exactly this took an EMPTY board's page to 1928px that way.
	#
	# THE BAR'S LANE IS ALWAYS KEPT (SCROLL_MODE_RESERVE), so the box's width
	# never depends on whether the bar is showing. Split into two columns, a
	# narrower list can come out SHORTER, because the break falls somewhere else.
	# Under AUTO, a list at the scale floor grew the bar, narrowed, got short
	# enough to lose it, widened, and so on. The test bot found it twice: on 5 Dec
	# 2026 it crashed the game, and ChecklistFlow's per-frame cap turned that into
	# a held frame; on 9 Dec, at 634.7 and 642.7 px, it was still looping a frame at
	# a time. This is the same fix ProofView's hosts carry for the same loop.
	_verify_scroll = ScrollContainer.new()
	_verify_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_verify_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_verify_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The box rides a plain frame so it can be SCALED to fit (_fit_checklist).
	_verify_fit = Control.new()
	_verify_fit.name = "ChecklistFit"
	_verify_fit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_verify_fit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_verify_fit.add_child(_verify_box)
	_verify_scroll.add_child(_verify_fit)
	_play_panel.add_child(_verify_scroll)
	_verify_fit.resized.connect(_queue_fit_checklist)
	_verify_box.minimum_size_changed.connect(_queue_fit_checklist)
	_left_col.minimum_size_changed.connect(_queue_fit_checklist)
	# …and the window: a resize is a different amount of room.
	_scroll.resized.connect(_queue_fit_checklist)
	_scroll.resized.connect(_queue_fit_board)
	_right_col.minimum_size_changed.connect(_queue_fit_board)
	# Built here rather than in _ready: it fills these two containers, so it cannot
	# exist before they do.
	_checklist = ReportChecklist.new(self, _verify_box, _launch_row)

	var done := HoverButton.new()
	_done_btn = done
	done.text = "✓  Completed Game"
	done.custom_minimum_size = Vector2(0, 40)
	done.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	done.add_theme_stylebox_override("normal", UITheme.flat(UITheme.SUCCESS.lerp(UITheme.BG, 0.5), 8, 8, 2, UITheme.SUCCESS))
	done.add_theme_stylebox_override("hover", UITheme.flat(UITheme.SUCCESS.lerp(UITheme.BG, 0.35), 8, 8, 2, UITheme.SUCCESS))
	done.add_theme_color_override("font_color", UITheme.SUCCESS.lerp(Color.WHITE, 0.45))
	done.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	# Pressing it IS the claim: "I completed this game." What you did to the
	# enemies is the checklist above it, ticked row by row — and what it raises is
	# the winning-run review (confirm_completed_game), because those rows are the
	# ones this button is the last chance to answer.
	done.pressed.connect(confirm_completed_game)
	# SIDE BY SIDE WITH THE ESCAPE (the owner, 11 Nov 2026: "open up more space for
	# the checklist by scrunching the complete and escape game so they are side by
	# side"). They resolve the same step, and stacked they cost the checklist a
	# whole button's height. Equal halves; the row is as tall as the taller one.
	_report_row = HBoxContainer.new()
	_report_row.name = "ReportRow"
	_report_row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	_report_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_panel.add_child(_report_row)
	done.size_flags_stretch_ratio = 1.0
	done.clip_text = true
	done.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_report_row.add_child(done)
	_wire_push_hover(done, func() -> int: return -1)
	_attempt_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_attempt_wrap.size_flags_stretch_ratio = 1.0
	# No frame of its own beside Completed Game: the button is the half.
	_attempt_wrap.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_report_row.add_child(_attempt_wrap)

	# The way out, directly under the way through — they resolve the same step, so
	# they belong together. Deliberately quieter than Completed Game: this is the
	# concession, not the goal. Tinted like the attempt strip's damage rather than
	# its success green, because the enemy still follows you out.
	#
	# ALWAYS ON SCREEN, DARKENED UNTIL IT OPENS. It used to be hidden outright
	# until can_escape(), which meant the one player who most needed to know there
	# was a way out — the one stuck on a game they cannot beat — was looking at a
	# panel that did not mention one. A greyed button with the price under it says
	# both things at once: there is a door, and here is what opens it.
	_escape_btn = HoverButton.new()
	_escape_btn.text = "🏃  Escape this game"
	_escape_btn.custom_minimum_size = Vector2(0, 40)
	_escape_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_escape_btn.size_flags_stretch_ratio = 1.0
	_escape_btn.clip_text = true
	_escape_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_escape_btn.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	_escape_btn.add_theme_stylebox_override("normal",
		UITheme.flat(UITheme.ACCENT.lerp(UITheme.BG, 0.78), 6, 8, 1, UITheme.ACCENT.lerp(UITheme.BG, 0.45)))
	_escape_btn.add_theme_stylebox_override("hover",
		UITheme.flat(UITheme.ACCENT.lerp(UITheme.BG, 0.6), 6, 8, 1, UITheme.ACCENT))
	_escape_btn.add_theme_color_override("font_color", UITheme.ACCENT)
	_escape_btn.add_theme_stylebox_override("disabled",
		UITheme.flat(UITheme.BG.lerp(UITheme.ACCENT, 0.06), 6, 8, 1,
			UITheme.ACCENT.lerp(UITheme.BG, 0.75)))
	_escape_btn.add_theme_color_override("font_disabled_color",
		UITheme.ACCENT.lerp(UITheme.BG, 0.55))
	_escape_btn.pressed.connect(escape_game)
	# ITS OWN ROW, under Completed and Lost a run.
	_play_panel.add_child(_escape_btn)

	# …and WHAT OPENS IT, in small text directly under the button it is about. Only
	# up while the button is down; an open door needs no instructions.
	_escape_hint = Label.new()
	_escape_hint.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	_escape_hint.add_theme_color_override("font_color",
		UITheme.ACCENT.lerp(UITheme.BG, 0.45))
	_escape_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_escape_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_play_panel.add_child(_escape_hint)

	# What the last game did to you, at the foot of the panel that asked you about
	# it. It had a full-width line of its own at the very bottom of the page — a
	# third copy of a result that already fires as a toast and is already kept in
	# GameLog, and one that pushed the board a row further down to say it.
	_log = _panel_label()
	_log.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	_play_panel.add_child(_log)


	set_process(false)

	# The toast layer: pickups, item procs and the repeat-beat Dash all post to
	# Notifications, and this is what makes them visible the instant they happen. It
	# used to be mounted by the (now cut) combat host, so nothing showed them.
	# Mounted on THIS screen (full-rect) rather than a bare CanvasLayer — the toast
	# stack anchors to its parent's top-right corner, and a Control hung straight off
	# a CanvasLayer has no rect to anchor to, which parks the stack off-screen.
	_toasts = NotificationToasts.new()
	add_child(_toasts)
	# …dead centre at the foot of the screen, its own default (the owner, 19 Dec
	# 2026). It used to be handed the lane under the board (set_lane), and there
	# it stood over the board's own foot.
	# …and the stack starts BELOW the header bar, which is opaque and drawn over
	# the toasts' layer: its own 56px inset was written against a page with no bar
	# pinned across the top of it.
	_fit_page_under_header()

# THE OFFERING'S TITLE AGAINST ITS BUTTON (see the heading in _build_ui). The two
# share one line, laid over each other. With room for the title, one line long,
# centred on the panel and clear of the button on both sides, it is centred on the
# panel; short of that, it keeps out from under the button and is centred on what
# the button leaves. Either way its floor is its longest word (beside the button,
# when it keeps clear of it), so it wraps between words and is never one letter a
# line.
#
# Decided by the line's width alone, never by anything this sets: the floor is at
# most the longest word and the button, well under the width that picks the
# centred layout (the whole title and the button twice), so the choice cannot
# hold itself in place.
var _select_head_clear: float = -1.0

func _fit_select_head() -> void:
	if _select_head == null or not is_instance_valid(_select_head) \
			or _select_head_btn == null or not is_instance_valid(_select_head_btn) \
			or _select_head_box == null:
		return
	var font: Font = _select_head.get_theme_font("font")
	var fs: int = _select_head.get_theme_font_size("font_size")
	var line: float = font.get_string_size(_select_head.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var word: float = 0.0
	for w in _select_head.text.split(" ", false):
		word = maxf(word, font.get_string_size(w, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	var beside: float = _select_head_btn.size.x + UITheme.GAP
	var width: float = (_select_head_box.get_parent() as Control).size.x
	var clear: float = 0.0 if width >= line + beside * 2.0 else beside
	# A margin on a box around the title, not on the title's own stylebox: a
	# Label centres its text on its whole width whatever its right content
	# margin says, so the text stood under the button all the same.
	if clear != _select_head_clear:
		_select_head_clear = clear
		_select_head_box.add_theme_constant_override("margin_right", int(clear))
	_select_head.custom_minimum_size.x = ceilf(word)

# --- the header, pinned to the screen --------------------------------------

# Where the header floats. Above every modal the RUN raises (scroll 120, item
# drop / shop card 122, event and boss notice 123, game choice 124, map 130) and
# below the two screens that stand in for the run rather than over it: the Atlas
# (140) and the end-of-run verdict (150). A run whose Health has already hit 0
# has nothing left for a Health chip to say, and the Atlas is a different page.
const HEADER_LAYER := UITheme.Layer.HEADER

# Mount `header` on its own CanvasLayer, in a bar across the top of the screen.
#
# The bar is OPAQUE, and that is the whole reason it is a PanelContainer rather
# than a bare row: it floats over an event's dimmed backdrop, and a line of text
# with a modal's scrim showing through it is unreadable at exactly the moment it
# matters most.
func _mount_header(header: Control) -> void:
	_header_layer = CanvasLayer.new()
	_header_layer.layer = HEADER_LAYER
	# The run's modals pause the tree behind them; the header is a readout, and a
	# readout that stops repainting while an event is open is the bug this is
	# fixing in a different shape.
	_header_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_header_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	# The page underneath keeps its clicks everywhere the bar itself isn't.
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A theme does not cross a CanvasLayer, so the chips, the menu button and its
	# popup would otherwise be drawn in Godot's stock grey.
	UITheme.dress(root)
	_header_layer.add_child(root)

	_header_bar = PanelContainer.new()
	_header_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_header_bar.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.BG_DEEP, 0, 8, 1, UITheme.BORDER.lerp(UITheme.BG_DEEP, 0.4)))
	_header_bar.add_child(header)
	root.add_child(_header_bar)

	# The page starts below the bar, whatever height the bar turns out to be — the
	# route strip's covers set it, and a future row would change it again.
	_header_bar.resized.connect(_fit_page_under_header)
	_fit_page_under_header()

# Inset the scrolling page by the header's height, so the first row of the page
# clears the bar floating over it.
func _fit_page_under_header() -> void:
	if _header_bar == null or not is_instance_valid(_header_bar):
		return
	var bar: float = maxf(_header_bar.size.y, _header_bar.get_combined_minimum_size().y)
	if _scroll != null and is_instance_valid(_scroll):
		_scroll.offset_top = 16.0 + bar
	# The toasts are NOT inset by the bar any more: they pile up from the bottom
	# edge now (NotificationToasts), which the header cannot reach.
	# And the same for everything that opens OVER the page. The bar is opaque and
	# floats above the modals, so a modal centred on the whole screen loses its top
	# to it — which is how the game-choice popup lost its title and the Atlas lost
	# the Close button that is the only way off it.
	_publish_header_strip(_header_layer == null or _header_layer.visible)

# Tell the shared modal machinery how much of the top of the screen this page's
# header bar is standing on — or that it isn't standing on any, when the bar is
# down or the page is gone. Everything that centres itself on screen reads this.
func _publish_header_strip(shown: bool) -> void:
	if not shown or _header_bar == null or not is_instance_valid(_header_bar):
		ModalScaffold.reserved_top = 0.0
		return
	ModalScaffold.reserved_top = maxf(_header_bar.size.y,
		_header_bar.get_combined_minimum_size().y)

# The attempt tracker (§3): the strip the player drives between runs of the real
# game. "Lost a run" is the only destructive button on the page, so it's tinted
# like damage and paired with an undo; the pips and the hint spell out what the
# next press will cost — a shield while any are left, Health after that.
func _build_attempt_strip() -> Control:
	var wrap := PanelContainer.new()
	wrap.add_theme_stylebox_override("panel",
		UITheme.flat(SHIELD_BLUE.lerp(UITheme.BG, 0.88), 6, 8, 1, SHIELD_BLUE.lerp(UITheme.BG, 0.55)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	wrap.add_child(row)

	_attempt_btn = HoverButton.new()
	# NO HOVER TEXT on either of these two. The button says what it does and the
	# pips beside it say what the next press costs — a paragraph explaining a verb
	# the player has already pressed a dozen times is a tooltip nobody reads twice.
	#
	# THE COST IS ON THE BUTTON, in a second line under the verb. It used to be a
	# sentence off to the right — "Every lost run gives the enemies a turn — your
	# shields stay" — which is a rule stated once, next to a button pressed forty
	# times, and it read as page furniture within a game or two. What the press
	# actually does is not a footnote to the press: it is what the button IS, so it
	# is written on it, in the terms the board is in, in the colour the board uses
	# for a turn going against you.
	_attempt_btn.text = attempt_button_text()
	_attempt_btn.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	_attempt_btn.add_theme_stylebox_override("normal", UITheme.flat(UITheme.DANGER.lerp(UITheme.BG, 0.62), 6, 8, 1, UITheme.DANGER.lerp(UITheme.BG, 0.35)))
	_attempt_btn.add_theme_stylebox_override("hover", UITheme.flat(UITheme.DANGER.lerp(UITheme.BG, 0.45), 6, 8, 1, UITheme.DANGER))
	_attempt_btn.pressed.connect(log_attempt)
	_attempt_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_attempt_btn)
	_wire_push_hover(_attempt_btn,
		func() -> int: return 1 if GameLoop2.lost_run_spawn_chance() > 0.0 else 0)

	_attempt_count = Label.new()
	_attempt_count.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	row.add_child(_attempt_count)

	# THERE ARE NO SHIELD PIPS ON THIS STRIP any more, and no "Shields" caption over
	# them. They were here because the glyph row over the hero was a shape nobody
	# had been taught to read, and a captioned copy in the panel was the teaching.
	# The board draws shields as SHIELDS now (BattlefieldView._fill_shields) —
	# armour art, with a clock on the ones that expire — and a picture of a shield
	# beside the portrait it is protecting needs no second copy in the paperwork.
	# Dropping it is what buys this panel the room to put the two verbs beside the
	# cover instead of under it.

	return wrap

# WHO A PRESS WOULD PUSH INTO YOU, shown only while the button is hovered (owner,
# 6 Nov 2026): the board outlines those bodies in red (BattlefieldView.
# show_push_preview) and a small line over the button says how many. `owed` is
# how many bodies the press stands up — -1 for the end-of-game bill, 1 for a lost
# run's spawn — answered at hover time, since the bill moves as the game goes.
func _wire_push_hover(btn: Control, owed: Callable) -> void:
	var note := Label.new()
	note.name = "PushNote"
	note.visible = false
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	note.add_theme_color_override("font_color", Color.WHITE)
	note.add_theme_stylebox_override("normal",
		UITheme.flat(UITheme.DANGER.lerp(UITheme.BG, 0.25), 6, 4, 1, UITheme.DANGER))
	note.z_index = 10
	btn.add_child(note)
	btn.mouse_entered.connect(func():
		var n: int = int(owed.call())
		var due: int = GameLoop2.pushes_due(n) if GameLoop2.game_in_play and n != 0 else 0
		if due <= 0 or _board == null:
			return
		_board.show_push_preview(GameLoop2.push_targets(n))
		note.text = push_note_text(due, n == 1)
		note.size = Vector2(btn.size.x, 22)
		note.position = Vector2(0, -24)
		note.visible = true)
	btn.mouse_exited.connect(func():
		note.visible = false
		if _board != null:
			_board.show_push_preview([]))

# The line over the button. A lost run only MAY spawn, so it quotes the chance.
func push_note_text(due: int, lost_run: bool) -> String:
	if lost_run:
		return "⚠ %d%%: an enemy pushed into you" % roundi(GameLoop2.lost_run_spawn_chance() * 100.0)
	return "⚠ %d %s pushed into you" % [due, "enemy" if due == 1 else "enemies"]

# The tracker button's two lines: the verb, then what the press costs — a turn,
# and the chance of a body walking on (GameLoop2.lost_run_spawn_chance).
func attempt_button_text() -> String:
	return "Lost a run  ⚔\n+1 Enemy Turn · %d%% spawn" % roundi(
		GameLoop2.lost_run_spawn_chance() * 100.0)

# Repaint the attempt strip: how many runs have been lost, the shields still
# standing (one pip each, and a lost run does not spend them), and what the next
# press does.
func _refresh_attempts() -> void:
	if _attempt_count == null:
		return
	var attempts: int = GameLoop2.attempts()
	var left: int = GameState.shields
	var bonus: int = GameState.bonus_shields
	_attempt_count.text = "Lost runs  %d" % attempts
	_attempt_count.add_theme_color_override("font_color",
		UITheme.TEXT if attempts == 0 else UITheme.ACCENT)
	# The shields are the BOARD's to draw (BattlefieldView._fill_shields). What the
	# strip still owes the player is the half of the rule the button's "+1 Enemy
	# Turn" cannot say — that a lost run does not spend one — and that rides the
	# count, which is the thing a lost run does move.
	_attempt_count.tooltip_text = ("Losing a run doesn't cost Shields; only hits do."
		+ "\nOn your character: %s and %s.") % [
			GameState.temp_shields_text(left), GameState.shields_text(bonus)]
	# Its card names the Enemy Turn the press costs, so that keyword explains itself.
	HoverCard.attach(_attempt_btn, {"title": "Lost a run", "accent": UITheme.DANGER,
		"lines": ["+1 Enemy Turn.", "%d%% chance a new enemy arrives."
			% roundi(GameLoop2.lost_run_spawn_chance() * 100.0)],
		"keywords": true})
	var live: bool = _phase == Phase.PLAYING and not GameLoop2.run_over
	_attempt_btn.disabled = not live or _resolving
	# …and the chance the press stands a body up (§3.2), which climbs with every
	# lost run that stood nothing up. On the button for the same reason the turn is.
	_attempt_btn.text = attempt_button_text()
	# THERE IS NO UNDO BESIDE THE TRACKER any more. It was there because the
	# tracker is hand-driven and a mis-click ought to be reversible, and it was
	# never worth what it cost to explain: it could only take back a turn played by
	# THIS session (the snapshots are runtime-only — a save carries the run, not its
	# undo history), so half the time it was a grey button with a paragraph saying
	# why. `GameLoop2.undo_attempt` and its snapshots stay — they are what makes a
	# turn a restore rather than a refund (§3) — they simply have no button.
	# The escape hatch opens after escape_after_lost_runs() lost runs of this game
	# (can_escape); until then it is up but dark, and the line under it counts
	# down. Its hover is a compact card rather than a paragraph of plain tooltip.
	if _escape_btn != null:
		_escape_btn.visible = live
		_escape_btn.disabled = not can_escape()
		HoverCard.attach(_escape_btn, escape_hover())
	if _escape_hint != null:
		var hint: String = escape_hint_text()
		_escape_hint.text = hint
		_escape_hint.visible = live and hint != ""

func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
	l.add_theme_color_override("font_color", UITheme.ACCENT.lerp(UITheme.TEXT, 0.25))
	return l

func _panel_label() -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.custom_minimum_size = Vector2(0, 24)
	return r

# Empty a rebuilt panel. The children are DETACHED as well as freed: queue_free
# alone leaves them in the tree until the end of the frame, so two refreshes in one
# frame — a pick that resolves and repaints immediately — would stack two copies of
# the same list.
func _clear(box: Control) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()

# The run's admin, behind one button. Save, New run and the way back to the main
# menu were three buttons parked across the top of the page for the whole run,
# and none of them is pressed while a decision is open — so they fold into the
# menu they were already standing next to.
# The header's own Map button (see the note where it is mounted). It opens the
# same window the offering's does — `open_map`, from wherever the run stands — so
# the two can never show different roads.
func _build_map_button() -> Button:
	var b := HoverButton.new()
	b.text = "🗺  Map"
	b.tooltip_text = "The road from here to the Amulet. Opens any time."
	b.pressed.connect(open_map)
	_header_map_btn = b
	return b

# ROGUELIKE RADIO (docs/roguelike-radio.md): skip, back, pause and the volume,
# from anywhere in a run. On the header for the reason the Map is — it is the one
# row no modal and no scroll position can put away. The 📻 alone, and beside it,
# while a song is loaded, its game's cover and back / pause / skip
# (RadioMiniPlayer), so the three controls reached for most are one click away.
func _build_radio_button() -> Control:
	var player := RadioMiniPlayer.make(open_radio, 0.0, 0)
	_header_radio_btn = player.radio_button
	return player

func open_radio() -> Node:
	if _radio_screen != null and is_instance_valid(_radio_screen):
		return _radio_screen
	_radio_screen = _open_full_screen(func(host): return load(RADIO_SCREEN_SCRIPT).open(host))
	return _radio_screen

# THE HISTORY BUTTON, next to the Map and for the same reason the Map is there:
# these are the two questions a player asks about a run they have stepped away
# from. The map says where you are; this says what has happened.
#
# The run has always written it all down (GameLog) — every game, every enemy that
# walked on, every event, item, piece of loot, shop purchase and lost run — and
# the only reader was a one-line readout showing the LAST thing that happened.
func _build_history_button() -> Button:
	var b := HoverButton.new()
	b.text = "🕮  History"
	b.tooltip_text = "Everything that happened this run, newest first, by game. Opens any time."
	b.pressed.connect(open_history)
	_header_history_btn = b
	return b

# The run's own record, over the page. One at a time — a second press while it is
# up is the player reaching for the button they are already looking at.
func open_history() -> Node:
	if _history_screen != null and is_instance_valid(_history_screen):
		return _history_screen
	var screen = load(RUN_LOG_SCREEN_SCRIPT).open(self)
	_history_screen = screen
	screen.finished.connect(func(): _history_screen = null)
	return screen

enum MenuItem { COLLECTION, TIER_LIST, SAVE, NEW_RUN, SETTINGS,
	MAIN_MENU, EXIT_GAME }

# THE MENU IS THREE GROUPS, AND THE GROUPS ARE NAMED.
#
# It was four entries under one unlabelled rule — Save / New run, then Main menu
# / Exit — which is fine for four and falls apart at eight. The three reference
# screens (the compendium, the tier board, the manual) were reachable only from
# the MAIN MENU, so answering "what does this item do", "have I met this enemy"
# or "how does this actually work" meant abandoning the run to go and look.
#
# The order is by what the entry does to the run, nearest-first:
#   INFORMATION — changes nothing. The group you open mid-decision, so it is the
#                 one the cursor lands on.
#   THIS RUN    — Save, New run: acts on the run you are in.
#   GAME        — Settings, Main menu, Exit: acts on the application. Last, and
#                 furthest from the cursor, because the two doors out are in it.
#
# `add_separator(text)` gives each group a real heading rather than a bare rule,
# which is what turns a list of eight into three lists of three.
func _build_menu_button() -> MenuButton:
	var mb := MenuButton.new()
	mb.text = "☰  Menu"
	mb.flat = false
	mb.tooltip_text = ("Look something up, save or restart this run, or leave.")
	var pop: PopupMenu = mb.get_popup()
	_place_menu_popup(mb, pop)
	pop.add_separator("Information")
	pop.add_item("▣  Collection", MenuItem.COLLECTION)
	pop.add_item("🏆  Tier List", MenuItem.TIER_LIST)
	pop.add_separator("This run")
	pop.add_item("💾  Save run", MenuItem.SAVE)
	pop.add_item("⟳  New run", MenuItem.NEW_RUN)
	pop.add_separator("Game")
	pop.add_item("⚙  Settings", MenuItem.SETTINGS)
	pop.add_item("←  Main menu", MenuItem.MAIN_MENU)
	pop.add_item("⏻  Exit game", MenuItem.EXIT_GAME)
	pop.id_pressed.connect(menu_action)
	return mb

# How far the popup hangs below the button, and how much of the canvas edge it
# will not stand on.
const MENU_POPUP_GAP := 4.0
const MENU_POPUP_MARGIN := 12.0

# WHERE THE MENU OPENS. Left to itself, `MenuButton` drops its popup below the
# button and left-aligned to it — and the ☰ Menu is the last thing on the header,
# hard against the right edge of the canvas. So the popup ran off the edge, got
# clamped flush against it with no margin at all, and ended up starting ~50px to
# the LEFT of the button that opened it: a dropdown visibly not hanging from its
# own button.
#
# Right edges flush instead, which is what a menu on the right side of a bar
# should do, then clamped inside the canvas so a longer entry can never push it
# off. Measured in `about_to_popup` rather than at build time — the popup's size
# is not known until it has its items, and it changes with the theme's font.
#
# `get_contents_minimum_size`, not `size`: on the FIRST open the popup has never
# been laid out and reports a stale 0, which would right-align it to the button's
# own right edge and hang the whole menu off the screen.
func _place_menu_popup(button: MenuButton, pop: PopupMenu) -> void:
	pop.about_to_popup.connect(func():
		if not is_inside_tree():
			return
		var want: Vector2 = pop.get_contents_minimum_size()
		var view: Vector2 = get_viewport_rect().size
		var anchor: Rect2 = button.get_global_rect()
		var at := Vector2(anchor.end.x - want.x, anchor.end.y + MENU_POPUP_GAP)
		at.x = clampf(at.x, MENU_POPUP_MARGIN, maxf(MENU_POPUP_MARGIN, view.x - want.x - MENU_POPUP_MARGIN))
		at.y = clampf(at.y, MENU_POPUP_MARGIN, maxf(MENU_POPUP_MARGIN, view.y - want.y - MENU_POPUP_MARGIN))
		pop.position = Vector2i(at.round()))

# Public so a test can press a menu entry without opening the popup.
func menu_action(id: int) -> void:
	match id:
		MenuItem.COLLECTION:
			open_collection()
		MenuItem.TIER_LIST:
			open_tier_list()
		MenuItem.SAVE:
			prompt_save()
		MenuItem.NEW_RUN:
			start_run()
		MenuItem.SETTINGS:
			open_settings()
		MenuItem.MAIN_MENU:
			prompt_main_menu()
		MenuItem.EXIT_GAME:
			prompt_quit()

# The door out, and the one exit that asks first — a live run is standing behind
# it. The autosave (see `autosave()`) means leaving is never a total loss, so the
# question is not "are you sure" but "in the save list or not", and the dialog
# offers the three answers that are actually different: name it and go, go, stay.
#
# Returned so a test can answer it without a click.
func prompt_quit() -> ConfirmationDialog:
	var dlg := ConfirmationDialog.new()
	dlg.title = "Exit game"
	dlg.dialog_text = ("Leave the game?\n\nYour run is autosaved, so Continue picks it "
		+ "back up. Save it under a name to also keep it in the save list.")
	# Wrapped to the size it is popped at below. Unwrapped, the second paragraph
	# is one line, and the dialog stretched to nearly the width of the screen.
	dlg.dialog_autowrap = true
	dlg.ok_button_text = "Exit"
	dlg.get_cancel_button().text = "Cancel"
	dlg.add_button("Save & exit", true, "save_and_exit")
	_offer_camp(dlg)
	dlg.confirmed.connect(quit_game)
	dlg.custom_action.connect(func(action: StringName):
		if action == &"save_and_exit":
			dlg.queue_free()
			prompt_save(quit_game))
	dlg.canceled.connect(func(): dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered(Vector2i(480, 230))
	return dlg

# The other door out of the run. Straight through when no camp is owed, as it
# always was; with one owed it asks, the way Exit does. Returned for tests (null
# when it went straight through).
func prompt_main_menu() -> ConfirmationDialog:
	if not load(CAMP_SCRIPT).can_camp():
		get_tree().change_scene_to_file("res://scenes/menu/MainMenu.tscn")
		return null
	var dlg := ConfirmationDialog.new()
	dlg.title = "Main menu"
	dlg.dialog_text = "Leave for the main menu? This run is autosaved up to your last move."
	dlg.dialog_autowrap = true
	dlg.ok_button_text = "Main menu"
	dlg.get_cancel_button().text = "Cancel"
	_offer_camp(dlg)
	dlg.confirmed.connect(func():
		get_tree().change_scene_to_file("res://scenes/menu/MainMenu.tscn"))
	dlg.canceled.connect(func(): dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered(Vector2i(480, 200))
	return dlg

# THE CAMP IS MADE ON THE WAY OUT (Camp.gd): a door out of the run with a camp
# owed says so and offers it. Taking a card saves and leaves for the main menu;
# backing out of the camp is back to the run, with its cards kept.
func _offer_camp(dlg: ConfirmationDialog) -> void:
	if not load(CAMP_SCRIPT).can_camp():
		return
	var n: int = GameState.games_beaten_since_camp.size()
	dlg.dialog_text += "\n\nYou have a camp to make: %s beaten since the last one." % [
		Plural.count(n, "game")]
	dlg.add_button("Make camp first", true, "camp")
	dlg.custom_action.connect(func(action: StringName):
		if action == &"camp":
			dlg.queue_free()
			open_camp())

func quit_game() -> void:
	get_tree().quit()

func _mini_button(text: String, cb: Callable) -> Button:
	var b := HoverButton.new()
	b.text = text
	b.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	b.pressed.connect(cb)
	return b

