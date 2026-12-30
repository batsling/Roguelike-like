class_name BattlefieldView
extends PanelContainer

# BattlefieldView — the MMBN-style board the overworld fights on, split out of
# Overworld2 so the board's geometry, painting and animation live in one file and
# the overworld itself stays a run-flow screen.
#
# The layout is: the hero on the left, a grid_cols() x grid_rows() grid of cells in
# the middle (column 1 = melee/front nearest the hero, column grid_cols() = spawn),
# and a slim off-field lane on the right for enemies with no room on the board.
# Enemies are not one-per-cell: each covers its GoalEnemyData footprint, so the
# board is a fixed grid of backdrop panels with a free-positioned OVERLAY on top
# holding one node per enemy, spanning that enemy's whole bounding box.
#
# The view owns no run state. It reads GameLoop2 on `refresh()` and reports the
# player's intent back through signals: the host spends the Push / Bomb charge and
# opens the inspect card (which must mount above the page, not inside the board).
#
# It's a PanelContainer so it hugs the board's real size — whatever the host puts
# beside it (the pack column) sits right against the off-field lane instead of being
# pushed to the far edge of the page.

# The player picked a direction arrow on `instance` (Push), or clicked Bomb for
# it. The host owns the charge, so it decides whether the verb actually happens.
signal push_requested(instance: int, dir: Vector2i)
# A FROZEN BODY pushed (Freeze, GameLoop2.push_frozen): the cell clicked and the
# way it was pushed. Its one free push, or a Push charge once that is spent — the
# loop decides which; not `push_requested`, which is for bodies.
signal frozen_push_requested(cell: Vector2i, dir: Vector2i)
signal bomb_requested(instance: int)
# An AIMED ITEM was pointed at a body (Staff of Flame). The item is handed back
# with it because the board is only holding it while the aiming lasts — what to do
# with the pair is the overworld's, which owns the pack and the spending.
signal item_aimed(item: ItemData, instance: int)
# An aimed item was pointed at a CELL rather than a body (Red Candle, §17). Its
# own signal rather than a Vector2i squeezed through the one above, because the
# two are answered differently at the far end: a body is an instance handle the
# effect looks up, a cell is ground that may have nothing on it at all.
signal item_aimed_at_cell(item: ItemData, cell: Vector2i)
# A THROWN piece of loot was pointed at a cell (potions-design.md §4.2). Its own
# signal for the same reason again: what comes back is a loot ENTRY and the slot
# it came out of, and spending it is the overworld's — the board only held it
# while the aiming lasted. `index` is the pack slot, or -1 for a loose piece.
signal loot_thrown_at_cell(entry: Dictionary, index: int, cell: Vector2i)
# An armed throw was PUT AWAY without landing — the player pressed Cancel, or the
# board stopped having a square to aim at. Nothing was spent, and the screen that
# armed it needs to know so it can come back rather than leaving the player on a
# board with a bottle that has silently gone nowhere.
signal loot_throw_cancelled(entry: Dictionary, index: int)
# A piece dragged OUT OF THE PACK and let go on a free square of the board: put it
# down there (docs/games-first-redesign.md §8.2, "putting loot down"). `index` is
# the piece's place in `GameState.loot_items`. The host moves it — the board only
# says where it was let go.
signal loot_put_down(index: int, cell: Vector2i)
# A Bomb was aimed at a CELL rather than at a body. Its own signal for the same
# reason `item_aimed_at_cell` is one: the far end spends the charge on ground
# (GameLoop2.bomb_cell) instead of on an instance handle.
signal bomb_cell_requested(cell: Vector2i)
# An enemy was clicked: the host opens the inspect card for it.
signal enemy_inspected(entry: Dictionary, col: int)

# The mouse moved onto (or off) a body. The host lights the checklist row that
# body's goal is written on, so "which of these lines is that thing" is answered
# by pointing at either half of the pair. `instance` is the body; `hovered` says
# which way it moved.
signal enemy_hovered(instance: int, hovered: bool)
# A repaint finished — the host repaints anything anchored to the board with it.
signal repainted
# The location chip beside the difficulty was clicked (docs/locations-design.md §6).
signal location_requested
# The Health the board is showing moved. During a resolve playback that is NOT
# the run's Health (which moved all at once, at report time) but the number the
# strikes have got through so far — the host's HUD follows it so both copies of
# the number say the same thing.
signal shown_hp_changed(hp: int)

var _battlefield: HBoxContainer
# The amulet-pressure strip across the top of the board (§7.4): how many turns
# the enemies take per game, why, and how big the board they take them on is.
# This is the mechanic's home — it sits ON the thing it governs, so the pace and
# the field it plays out on are read in one glance.
var _pressure_panel: HoverPanel
# The full hops-to-turns ladder, as text. The hover draws a condensed card now,
# and this is kept because it is the LONG form the same facts have — the manual
# and any future full readout should quote this rather than re-derive it.
var _pressure_ladder_text: String = ""
var _pressure_turns: Label          # "DIFFICULTY", the strip's heading
var _tier_rungs: Array = []          # the tier's four pips, Low → Insane
var _pressure_rungs: Array = []     # the three ladder pips, far -> near
var _pressure_why: Label            # "Amulet 4 hops away — Closing"
var _spawn_price: Label             # "☠ +2 on a loss" (§19.8)
var _boss_count: Label              # "boss in 2 spawns" (§19.8)
var _size_label: Label              # "Medium difficulty"
var _location_chip: LocationChip     # the run's location, beside the difficulty
var shop_bar_slot: HBoxContainer    # where the shop bar stands, on the same line
# The page's shop bar chip, handed over BEFORE the board enters the tree (the
# strip is built in _ready). Null on a board nothing gave one to (a test's, the
# Collection's preview), which simply has no bar.
var shop_bar: Control = null
var _hero_icon: TextureRect
var _hero_hp: Label
var _hero_statuses: HBoxContainer   # the player's statuses, under the portrait (§13)
# The Health the hero READS AS while a resolve plays back, or -1 when the label
# just says what GameState says. The run's Health moves the instant a game is
# reported — every strike of the resolve has already landed by the time the first
# one is drawn — so a label wired straight to GameState shows the total before
# the animation has shown a single blow. During a playback the label is driven by
# the strikes instead, dropping as each one connects (see animate_resolve).
var _hp_shown: int = -1
# Which playback the scheduled callbacks belong to. A resolve interrupted by the
# next one must not have its leftover timers keep subtracting from the new one's
# Health.
var _fx_gen: int = 0
# Shields — the armour the game in play granted (§3), drawn over the hero: one
# SHIELD SPRITE per shield still standing, each of them one whole hit that will
# not land. Nothing hollow beside them any more: a lost run costs a turn of the
# board, not a shield, so they only ever go by being hit.
#
# THEY USED TO BE GLYPHS — "◈◈◆◆◆" in a Label, permanent then temporary, and the
# difference between the two pools was the shape of a character the player had to
# have learnt. It is art now (UITheme.SHIELD_ART), and the temporary ones carry
# the same clock badge every temporary status carries, so "this goes when I hand
# the game in" is one symbol with one meaning wherever it appears. That is also
# what let the attempt strip's captioned pip column go: the board says it.
var _hero_shields: HBoxContainer
# What the shield row is SHOWING while a resolve plays back: (temporary,
# permanent), or (-1, -1) the rest of the time, when it draws the run's real
# pools. The same trick `_hp_shown` plays on the Health line and for the same
# reason — the run's state has already moved on by the time the animation starts,
# so without this the shields are simply gone before the blow that broke them is
# drawn, and the one thing a shield exists to do is never seen happening.
var _shields_shown := Vector2i(-1, -1)
var _field: Control                  # fixed-size board the two layers stack inside
var _put_down_layer: Control         # takes a pack piece let go on a free square
var _cell_layer: Control             # the static backdrop of empty cells
# The board dimensions the backdrop was last drawn at. The grid can GROW mid-run
# (Mine-r Construction), so the panels are rebuilt when this stops matching
# GameLoop2 rather than being laid down once and trusted forever.
var _cells_drawn := Vector2i.ZERO
# The board's FURNITURE (§17), in two layers because the two halves belong on
# opposite sides of the bodies: units stand on the floor UNDER an enemy, and a
# tile effect is drawn as a strip at the foot of its cell OVER one, so that
# burning ground is still readable with something standing on it.
var _ground_layer: Control           # units, and the per-cell hover for both
var _tile_layer: Control             # the tile-effect strips, above every body
var _enemy_layer: Control            # free-positioned enemy nodes, drawn over the board
# Health / damage / status badges live on their own layer ABOVE every body, so an
# enemy overlapping another never hides what that other one is about to do to you.
var _badge_layer: Control
# A LIFTED body's picture and its own badges, over every other body's badges
# (`_set_lifted`). The body's node stays in the enemy layer and keeps the mouse.
var _lift_layer: Control
var _enemy_nodes: Dictionary = {}    # instance -> the node currently drawing it
# instance -> a Callable that repaints that body for the current lit/selected
# state. Rebuilt with the bodies on every refresh (a node's paint closes over its
# own frames), and the single way anything lights an enemy up.
var _repaint_fns: Dictionary = {}
# The body the mouse is actually over (0 = none), and the ones something ELSE
# asked to be lit — today the checklist rows beside the board (`highlight`).
# Either one lights a body; they are kept apart so a highlight ending doesn't
# darken a body the mouse is still sitting on.
var _hovered_instance: int = 0
var _highlighted: Dictionary = {}
var _offgrid_box: Control            # overflow queue just off the grid's right edge, lane by lane
var _offgrid_label: Label = null     # "off field", over the column while anything waits
const OFFGRID_TOKEN := 44
# A ray going off (_draw_last_strike): the line draws out, holds, and fades.
const RAY_DRAW_SEC := 0.35
const RAY_HOLD_SEC := 0.5
const RAY_FADE_SEC := 0.4
var _fx_layer: Control               # overlay for damage numbers + sliding ghosts
# Bodies (and their badges) currently hidden behind a travelling ghost. Held for
# the whole multi-turn playback rather than per slide — an enemy that walks on
# turn 1 and stands still on turn 3 has no last ghost to hand it back.
var _hidden_parts: Array = []
# instance -> portrait, as of the last capture_positions — what a body that left
# the board during a resolve is drawn with while it fades out.
var _captured_art: Dictionary = {}
var _slide_ghosts: Dictionary = {}   # instance -> the one ghost standing in for it mid-playback
var _punch_tweens: Array = []
# Whether the game being played right now shows in the off-field lane. Kept from
# the last refresh so a click can repaint without the host passing it again.
# The hero portrait, resolved once per character rather than on every repaint.
var _hero_id: StringName = &""
var _hero_tex: Texture2D = null
# THE PLAYER ON THE BOARD (docs/players-design.md §6): the frame draws the player,
# the character rides on it as a round badge at the top-left, and each answers a
# hover with its own card.
var _hero_frame: HeroFrame = null
var _hero_badge: CharacterBadge = null
const HERO_BADGE := 0.34   # the badge's edge, as a share of the frame's width
const HERO_BADGE_MIN := 30

# THE BODY A PUSH IS AIMING AT, and nothing else (0 = none). A push is the one
# verb that needs two clicks — pick the body, then pick which way it is shoved —
# so the body it is half-way through aiming at has to live somewhere between them.
#
# IT USED TO BE A PERSISTENT SELECTION: every click on any body set it, it stayed
# set for the rest of the game, the board drew that body in the selected style,
# and a strip above the grid read "Click an enemy: > Carcass (col 3, row 2)". So
# the board tracked the LAST THING CLICKED as if that were a decision, when the
# click had usually just been someone reading a card — and the verbs aimed at it
# from a distance, which is why arming one had to clear it first. Targeting is a
# thing a verb does after it is armed now; the rest of the time a click on a body
# is a click on a body, and opens its card.
var push_target: int = 0
# The FROZEN BODY whose push arrows are showing (its group, GameLoop2.frozen_cells),
# or 0. Picked by clicking the ice, outside the Push verb: its push is free.
var frozen_target: int = 0
var push_btn: Button
var bomb_btn: Button
var _toolbar: Control                # the hint + Cancel bar; hidden when empty
var _hero_verbs: HBoxContainer       # Push and Bomb, under the portrait
var aim_btn: Button                  # only on screen while an item is aiming
var _hint_label: Label
# THE ARMED AIM — ONE SYSTEM FOR EVERYTHING THE BOARD CAN BE POINTED WITH (the
# owner, 18 Oct 2026). Push, Bomb, an aimed relic (Staff of Flame, Red Candle), a
# piece of loot (a thrown potion, a zapped wand, a swung weapon, a played card) and
# a pick of bodies (Scare Monster's "which to Stun") are all the same bargain: the
# verb is ARMED first and AIMED second, the board lights what it may be pointed at,
# the click is what spends it, and nothing is spent until then — so arming,
# re-aiming and Cancel are all free. They used to be five fields with five arm and
# cancel functions, and every click handler, hint and validity check written out
# once per field. Now there is one record and the five are uses of it.
#
# `_aim` is {} when nothing is armed, otherwise {"use": …} and what that use needs:
#   &"push"  — Push. A click on a body picks it (`push_target`) and arrows appear on
#              every side a shove could land on; the arrow spends the charge.
#   &"bomb"  — Bomb. A click on a square (or the body on it) spends the charge.
#   &"item"  — "item": the relic armed from the pack. Body- or tile-aimed by its own
#              `target_kind`.
#   &"loot"  — "entry": the piece of loot ({type, id}), "index": the pack slot it
#              will be spent out of, or -1 for a loose piece. Aims at ground.
#   &"pick"  — "pick": an OwnedPick whose candidates are body instance handles. A
#              click chooses (again un-chooses); the pick resolves itself.
#
# ONLY ONE IS ARMED AT A TIME, and arming one puts the other away — except a PICK,
# which is the answer to a question a use has already asked and is waiting on, so
# nothing displaces it (`arm`).
var _aim: Dictionary = {}

# The questions the rest of the board, the overworld and the tests ask, as VIEWS of
# the one record. Read-only: arming and disarming go through `arm` / `disarm`.
var push_mode: bool:
	get: return aim_use() == &"push"
var bomb_mode: bool:
	get: return aim_use() == &"bomb"
var aiming_item: ItemData:
	get: return _aim.get("item") if aim_use() == &"item" else null
var throwing_loot: Dictionary:
	get: return _aim.get("entry", {}) if aim_use() == &"loot" else {}
var _throw_index: int:
	get: return _loot_aim_index(_aim) if aim_use() == &"loot" else -1
var body_pick:
	get: return _aim.get("pick") if aim_use() == &"pick" else null
# The bodies an armed verb can be pointed at, as a set of instance handles.
# Rebuilt at the top of every repaint (`refresh`) rather than asked per body, so
# the whole board is drawn against one answer.
var _armed: Dictionary = {}
var _arrow_layer: Control            # the direction arrows, above every body
var _boss_warning: Label             # "the next spawn brings a boss", above the grid
var _pressure_small: Control         # the strip's small-print row, which the warning replaces
var _strike_layer: Control           # what the last swing hit (GameLoop2.last_strike)
var _flash_layer: Control            # the one-off flash of a swing; frees itself
const STRIKE_FLASH_SEC := 0.32
var _drawn_strike: Dictionary = {}   # the record last drawn, so a new one pulses once
# True for the duration of refresh(), and the reason is a real crash rather than
# bookkeeping. refresh() DETACHES every body on the board, and detaching the one
# the mouse happens to be over makes Godot fire that body's `mouse_exited` — from
# inside the loop that is removing it. The handler's job is to put the body back
# in its resting draw order, so it calls move_child on a parent that is mid-
# removal and Godot refuses it ("Parent node is busy setting up children"). The
# hover handlers check this and do nothing: the repaint is about to rebuild every
# node they would have been reordering anyway.
var _repainting: bool = false

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_build()

# The current character's board portrait. Cached against the character id so a
# repaint doesn't re-resolve the CharacterData every time.
#
# THE FULL IMAGE, not the icon. `icon` is a token — the small round avatar the
# combat build stood on a tile — and it is what this drew, because the hero was a
# 64px square beside the grid. It is the wrong art for the job now: this is the
# one picture of WHO the run is, standing at the head of the board with the
# shields over it and the Health under it, and a token there reads as a
# placeholder for a portrait rather than as the character. `portrait` is the full
# figure (images2.0/characters/Full), and the frame is shaped for it (HERO_ASPECT).
#
# The icon is still the fallback, for a character authored without a full image,
# and it is still what the header's small chip uses (Overworld2._build_character_chip)
# — a token IS the right art in a 26px box, where a full figure would be a smudge.
#
# THE CHARACTER, WITH THE PLAYER ON IT (docs/players-design.md §6; the owner,
# 15 Dec 2026, turning round the 13 Nov layout): the frame shows the CHARACTER
# going through the level, and the player is the round badge at its top-left. A
# player with no art (the basic player) has no badge. The player's art fills the
# frame only for a character with none.
func _hero_texture() -> Texture2D:
	# The worn hat is part of the key: changing it changes the picture.
	var id: StringName = StringName("%s/%s/%s" % [GameState.player_id, GameState.character_id,
		Cosmetics.hat(GameState.player_id).get("key", "")])
	if id != _hero_id:
		_hero_id = id
		var pl: PlayerData = GameState.player()
		var ch: CharacterData = Data.get_character2(GameState.character_id)
		_hero_tex = ch.shown_portrait() if ch != null else null
		if _hero_tex == null and pl != null:
			_hero_tex = pl.shown_portrait()
	return _hero_tex

# Whether the frame wears the PLAYER's badge: a player with art of their own, on
# a character whose portrait fills the frame.
func shows_player() -> bool:
	var pl: PlayerData = GameState.player()
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	return pl != null and pl.portrait != null and ch != null and ch.shown_portrait() != null

# The grid cell edge, in px. It is NOT a constant, because the board is not a
# constant size: every difficulty step adds a column and a row (4x4 at Low up to
# 7x7 at Insane, and Mine-r Construction adds more on top), and a board drawn at
# a fixed 84px cell runs off the right of a 1280px page well before it gets
# there. So the cells are fitted to a WIDTH BUDGET instead — big and readable at
# 4x4, tighter as the ground opens up — which keeps the board inside the column
# it shares with the offering at every tier.
# 94 rather than 90 (the owner, 18 Nov 2026: "lets make the grid a little
# larger"): 16px more board on a 4x4, which is what the gap under the board could
# give while still holding the two toasts that stand there.
const CELL_MAX: int = 94            # cell edge on the smallest board
const CELL_MIN: int = 44            # never smaller than this, whatever the tier
const CELL_SEP: int = 6
# How wide the grid itself (cells + gutters, excluding the hero and the off-field
# lane) is allowed to get. Sized so the whole battlefield panel stays inside the
# right-hand column with the offering beside it — see Overworld2's stage.
#
# RAISED WITH THE LEFT COLUMN'S DIET. The number is what the board may take out of
# the page's width, and it was set when the checklist beside it was carrying a
# Notes button on every row, a captioned column of shield pips and two full-width
# buttons stacked under the cover. None of those are there now, so the room they
# were holding is the board's — the picture of who you are and the ground the
# bodies are walking over are what a player actually looks at.
const FIELD_WIDTH_BUDGET: int = 470
# …and how TALL. Same idea, other axis, and it exists for the same reason the
# width budget does: the overworld is meant to fit a 720p window without
# scrolling, and a board fitted only across still ran a 7x7 grid off the bottom
# of one. It binds on nothing but the big boards — a 4x4 is capped by CELL_MAX
# long before either budget is the constraint.
const FIELD_HEIGHT_BUDGET: int = 400
# …and what it drops to when something is mounted UNDER the board — a node's shop,
# or the machines standing at this game. The right column is 626px of a 688px
# page with about five pixels to spare, so a panel below the board has nowhere to
# come from: it has to come out of the board. At 190 a 4x4 still draws at a
# readable cell and the page stays on one screen; the board springs back to the
# full budget the moment the panel goes, which is when you travel on.
const FIELD_HEIGHT_BUDGET_SHARED: int = 190

# The budget in force right now. Static, because `fitted_cell` is what every
# caller measures against and it is a static answer to "how big is a cell on a
# board this wide" — there is only ever one board on screen.
static var _height_budget: int = FIELD_HEIGHT_BUDGET
# A ceiling on the GRID's height set from the room the page actually has
# (Overworld2._fit_board_to_room), or -1 for none. The budgets above are sized for
# a 720-tall canvas with the header at its usual height, and the right column fit
# that with 2 px to spare: a header a few pixels taller (a Fracture chip, a taller
# route strip) put a scroll bar down the page (the owner, 26 Nov 2026). The page
# measures what the column is over by and the board gives up exactly that much.
static var _height_cap: int = -1

# Set (or, with -1, lift) the cap. True when it moved, so the caller refits only
# when there is something to refit.
static func set_height_cap(px: int) -> bool:
	if px == _height_cap:
		return false
	_height_cap = px
	return true

static func height_cap() -> int:
	return _height_cap

# …AND ACROSS, for a board the widest canvas cannot hold even at CELL_MIN. Every
# relic that grows the ground adds a column, and copies stack: the test bot's
# session VH carried 23 Mine-R Constructions (Ultra Duplicators), a board of ~37
# columns, 1,850px at the smallest readable cell, and the page ran off the right
# of a canvas already at Settings.CANVAS_MAX_WIDTH (10 Dec 2026). The page
# measures what it is over by (Overworld2._fit_board_across) and the grid gives
# up exactly that much, its cells going under CELL_MIN only then, and never under
# CELL_FLOOR. -1 for none, which is every board an ordinary run builds.
static var _width_cap: int = -1
const CELL_FLOOR: int = 16

static func set_width_cap(px: int) -> bool:
	if px == _width_cap:
		return false
	_width_cap = px
	return true

static func width_cap() -> int:
	return _width_cap

static func is_sharing_column() -> bool:
	return _height_budget == FIELD_HEIGHT_BUDGET_SHARED

# Tell the board it is sharing its column (or has stopped). Returns true when the
# budget actually moved, so the caller only rebuilds when there is something to
# rebuild — this runs off a signal that fires for every machine press.
static func set_sharing_column(shared: bool) -> bool:
	var want: int = FIELD_HEIGHT_BUDGET_SHARED if shared else FIELD_HEIGHT_BUDGET
	if want == _height_budget:
		return false
	_height_budget = want
	return true

# The fitted cell edge and its step, recomputed whenever the grid changes size
# (_rebuild_cells). Everything that positions or sizes anything on the board
# reads these rather than a constant.
var _cell: int = CELL_MAX
var _cell_step: int = CELL_MAX + CELL_SEP

# The largest cell that fits a `cols` x `rows` board inside BOTH budgets, clamped
# to the readable range. The tiers add a column and a row together, so a square
# board is the normal case and `rows` defaults to matching; it is only passed
# separately by something that widens one axis on its own.
static func fitted_cell(cols: int, rows: int = -1) -> int:
	if cols <= 0:
		return CELL_MAX
	var r: int = rows if rows > 0 else cols
	var per_w: float = float(FIELD_WIDTH_BUDGET - (cols - 1) * CELL_SEP) / float(cols)
	var budget: int = _height_budget if _height_cap < 0 else mini(_height_budget, _height_cap)
	var per_h: float = float(budget - (r - 1) * CELL_SEP) / float(r)
	var cell: int = clampi(int(floor(minf(per_w, per_h))), CELL_MIN, CELL_MAX)
	if _width_cap >= 0:
		var per_cap: float = float(_width_cap - (cols - 1) * CELL_SEP) / float(cols)
		cell = mini(cell, maxi(CELL_FLOOR, int(floor(per_cap))))
	return cell
# Shields (§3) share the overworld's steel blue.
const SHIELD_BLUE := Color(0.62, 0.78, 0.95)
# Everything on the board layers by TREE ORDER, never z_index: z_index is relative
# to the parent and would punch the board out through anything drawn later in the
# scene — the enemy info card and the reward screens sit above the battlefield
# precisely because they're mounted after it.

# A Control whose clickable area is only the cells its enemy actually FILLS, so
# the empty notch inside an L-shaped body stays clickable for whatever stands
# behind it — the bounding box is for drawing, the mask is for input.
class FootprintControl extends Control:
	var cells: Array = []            # Vector2i(col offset, row offset), solid only
	var cell_size: float = 84.0
	var step: float = 90.0

	func _has_point(point: Vector2) -> bool:
		for c in cells:
			if Rect2(Vector2(c.x, c.y) * step, Vector2(cell_size, cell_size)).has_point(point):
				return true
		return false

	# A body's hover is the condensed version of the card its click opens: art,
	# name in its threat colour, what is riding on it, and when it next swings.
	func _make_custom_tooltip(_for_text: String) -> Object:
		return HoverCard.of(self)

# A BODY BIGGER THAN ONE CELL, FRAMED AS ONE SHAPE (the owner, Oct 2026). It used
# to be one rounded frame per cell, so a 2x2 spider read as four enemies sharing a
# picture. Now the body is filled across its cells AND the gutters between them,
# and the border runs only round the outside of that region, so an L is drawn as
# an L. The board's own empty squares are still under it (the backdrop is a
# separate layer), which is what keeps the grid readable through a big body.
#
# Worked on a lattice twice as fine as the board: even indices are cells, odd ones
# the gutters between them. A gutter is part of the body when the cells on both
# sides of it are; a gutter CROSSING when all four cells round it are.
class FootprintFrame extends Control:
	var cells: Array = []            # Vector2i(col offset, row offset), solid only
	var cell_size: float = 84.0
	var step: float = 90.0
	var fill: Color = Color.BLACK
	var border: Color = Color.WHITE
	var width: float = 2.0
	var _solid: Dictionary = {}

	func set_cells(c: Array) -> void:
		cells = c
		_solid = {}
		var has: Dictionary = {}
		for v in c:
			has[Vector2i(v)] = true
		var max_x: int = 0
		var max_y: int = 0
		for v in c:
			max_x = maxi(max_x, int(v.x))
			max_y = maxi(max_y, int(v.y))
		for i in range(2 * max_x + 1):
			for j in range(2 * max_y + 1):
				var x0: int = i / 2
				var y0: int = j / 2
				var on: bool
				if i % 2 == 0 and j % 2 == 0:
					on = has.has(Vector2i(x0, y0))
				elif i % 2 == 1 and j % 2 == 0:
					on = has.has(Vector2i(x0, y0)) and has.has(Vector2i(x0 + 1, y0))
				elif i % 2 == 0 and j % 2 == 1:
					on = has.has(Vector2i(x0, y0)) and has.has(Vector2i(x0, y0 + 1))
				else:
					on = has.has(Vector2i(x0, y0)) and has.has(Vector2i(x0 + 1, y0)) \
						and has.has(Vector2i(x0, y0 + 1)) and has.has(Vector2i(x0 + 1, y0 + 1))
				if on:
					_solid[Vector2i(i, j)] = true
		queue_redraw()

	func is_solid(u: Vector2i) -> bool:
		return _solid.has(u)

	func _unit_rect(u: Vector2i) -> Rect2:
		var gap: float = step - cell_size
		var x: float = float(u.x / 2) * step + (cell_size if u.x % 2 == 1 else 0.0)
		var y: float = float(u.y / 2) * step + (cell_size if u.y % 2 == 1 else 0.0)
		return Rect2(x, y, gap if u.x % 2 == 1 else cell_size, gap if u.y % 2 == 1 else cell_size)

	# ROUNDED LIKE A ONE-CELL BODY (the owner, Oct 2026): every corner of the
	# shape, outside and inside, takes the same radius the single frames' StyleBox
	# has. The cells and gutters are unioned into one outline, then closed (grown
	# and shrunk, which rounds the inside corners) and opened (shrunk and grown,
	# which rounds the outside ones). The border is that outline pulled in by half
	# its width, so it sits inside the edge the way a StyleBox border does.
	const RADIUS := 6.0

	func outline() -> PackedVector2Array:
		var shape: PackedVector2Array = PackedVector2Array()
		for u in _flood_order():
			var r: Rect2 = _unit_rect(u)
			var quad := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y),
				r.end, Vector2(r.position.x, r.end.y)])
			if shape.is_empty():
				shape = quad
				continue
			var merged: Array = Geometry2D.merge_polygons(shape, quad)
			shape = _largest(merged)
		if shape.is_empty():
			return shape
		shape = _largest(Geometry2D.offset_polygon(shape, RADIUS, Geometry2D.JOIN_ROUND))
		shape = _largest(Geometry2D.offset_polygon(shape, -RADIUS, Geometry2D.JOIN_ROUND))
		shape = _largest(Geometry2D.offset_polygon(shape, -RADIUS, Geometry2D.JOIN_ROUND))
		return _largest(Geometry2D.offset_polygon(shape, RADIUS, Geometry2D.JOIN_ROUND))

	# The solid units in an order where each one shares an edge with one already
	# taken, so every merge above joins onto the shape. In plain lattice order a unit
	# could arrive before the gutter linking it to the rest — the top cell of
	# Skeletal Bastion's L did — and merging it then gave TWO polygons, of which
	# `_largest` kept the other one and dropped that cell from the outline.
	func _flood_order() -> Array:
		var out: Array = []
		if _solid.is_empty():
			return out
		var seen: Dictionary = {}
		var queue: Array = [_solid.keys()[0]]
		seen[queue[0]] = true
		while not queue.is_empty():
			var u: Vector2i = queue.pop_front()
			out.append(u)
			for d in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
				var n: Vector2i = u + d
				if _solid.has(n) and not seen.has(n):
					seen[n] = true
					queue.append(n)
		return out

	static func _largest(polys: Array) -> PackedVector2Array:
		var best := PackedVector2Array()
		var best_area: float = -1.0
		# By bounding box: a hole (which a footprint never has) is always inside
		# the outline round it, so the largest is the outline.
		for poly in polys:
			if (poly as PackedVector2Array).is_empty():
				continue
			var r: Rect2 = Rect2(poly[0], Vector2.ZERO)
			for v in poly:
				r = r.expand(v)
			if r.get_area() > best_area:
				best_area = r.get_area()
				best = poly
		return best

	func _draw() -> void:
		var shape: PackedVector2Array = outline()
		if shape.size() < 3:
			return
		draw_colored_polygon(shape, fill)
		var inner: PackedVector2Array = _largest(
			Geometry2D.offset_polygon(shape, -width * 0.5, Geometry2D.JOIN_ROUND))
		if inner.size() < 3:
			return
		inner.append(inner[0])
		draw_polyline(inner, border, width, true)

# THE LINE A RAY TAKES (RayAim), drawn over the squares it lights: the path in
# board pixels, a ring at each bounce and a dot where it stops. Never clickable.
class RayLine extends Control:
	var points: PackedVector2Array = PackedVector2Array()
	var color: Color = Color.WHITE
	# How much of the path is drawn, 0..1 along its length — tweened by a ray going
	# off so the line is seen being made rather than appearing whole. 1 for the aim
	# preview, which is a plan rather than an event.
	var grow: float = 1.0:
		set(v):
			grow = v
			queue_redraw()

	# The path cut to `grow` of its length, plus how many bounces it has passed.
	func _drawn() -> PackedVector2Array:
		if grow >= 1.0:
			return points
		var total: float = 0.0
		for i in range(1, points.size()):
			total += points[i - 1].distance_to(points[i])
		var left: float = total * clampf(grow, 0.0, 1.0)
		var out := PackedVector2Array([points[0]])
		for i in range(1, points.size()):
			var seg: float = points[i - 1].distance_to(points[i])
			if seg >= left:
				out.append(points[i - 1].lerp(points[i], left / maxf(seg, 0.001)))
				return out
			left -= seg
			out.append(points[i])
		return out

	func _draw() -> void:
		var drawn: PackedVector2Array = _drawn()
		if drawn.size() < 2:
			return
		draw_polyline(drawn, Color(0, 0, 0, 0.45), 6.0, true)
		draw_polyline(drawn, color, 3.0, true)
		for i in range(1, drawn.size() - 1):
			draw_arc(drawn[i], 6.0, 0.0, TAU, 20, color, 2.0, true)
		draw_circle(drawn[drawn.size() - 1], 5.0, color)

# A ray's points (board units, RayAim) as pixels on the field: column c's left
# edge is x = c, so the hero's column sits left of the field at negative x.
func _ray_pixels(points: Array) -> PackedVector2Array:
	var field: Vector2 = _field_size()
	var cols: float = maxf(1.0, GameLoop2.grid_cols())
	var rows: float = maxf(1.0, GameLoop2.grid_rows())
	var out := PackedVector2Array()
	for p: Vector2 in points:
		out.append(Vector2((p.x - 1.0) / cols * field.x, p.y / rows * field.y))
	return out

func _ray_line(points: Array, color: Color) -> RayLine:
	var line := RayLine.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.points = _ray_pixels(points)
	line.color = color
	return line

# Board size in px: grid_cols() x grid_rows() cells with a gutter between them.
func _field_size() -> Vector2:
	return Vector2(
		GameLoop2.grid_cols() * _cell + (GameLoop2.grid_cols() - 1) * CELL_SEP,
		GameLoop2.grid_rows() * _cell + (GameLoop2.grid_rows() - 1) * CELL_SEP)

# Lay down the backdrop: one empty panel per cell, column 1 nearest the hero.
# Cheap and idempotent — it returns untouched unless the board actually changed
# size, which a difficulty step (§7.3) or a Mine-r Construction does, and then it
# also re-sizes the field so the new column and row have somewhere to be.
#
# When the board GREW, the cells that weren't there a moment ago are lit and
# pulsed in the accent colour. The board silently becoming a size larger is the
# kind of change a player feels ("that took longer to reach me") without ever
# seeing, so the new ground says so itself, wherever the growth came from.
# Re-fit the board to the budget in force now, without the grid having changed
# size. `_rebuild_cells` short-circuits on unchanged dimensions — right when the
# trigger is the board gaining a column, wrong when the trigger is the COLUMN IT
# LIVES IN being shared with a shop or a machine.
# The grid's drawn height in px at the cell it is fitted to now.
func grid_height() -> int:
	var rows: int = maxi(1, _cells_drawn.y)
	return rows * _cell + (rows - 1) * CELL_SEP

# …and its drawn width.
func grid_width() -> int:
	var cols: int = maxi(1, _cells_drawn.x)
	return cols * _cell + (cols - 1) * CELL_SEP

# The cell edge it is fitted to now.
func cell_edge() -> int:
	return _cell

func refit() -> void:
	_cells_drawn = Vector2i(-1, -1)
	_rebuild_cells()
	refresh()


func _rebuild_cells() -> void:
	if _cell_layer == null:
		return
	var dims := Vector2i(GameLoop2.grid_cols(), GameLoop2.grid_rows())
	if dims == _cells_drawn:
		return
	var was: Vector2i = _cells_drawn
	_cells_drawn = dims
	# A wider board means smaller cells (fitted_cell): this is the one place the
	# board's size changes, so it is the one place the cell edge is re-fitted.
	_cell = fitted_cell(dims.x, dims.y)
	_cell_step = _cell + CELL_SEP
	_scale_hero()
	for c in _cell_layer.get_children():
		_cell_layer.remove_child(c)
		c.queue_free()
	_field.custom_minimum_size = _field_size()
	if _offgrid_box != null:
		_offgrid_box.custom_minimum_size = Vector2(OFFGRID_TOKEN, _field_size().y)
	# Every backdrop panel looks the same, so one shared StyleBox does for all of
	# them instead of rows x cols identical copies.
	var empty_style: StyleBox = UITheme.flat(UITheme.BG.lerp(UITheme.PANEL, 0.4), 6, 4, 1, UITheme.BORDER.lerp(UITheme.BG, 0.3))
	# The one exception: ground that is new this repaint gets its own lit style.
	var grew: bool = was != Vector2i.ZERO and (dims.x > was.x or dims.y > was.y)
	var new_style: StyleBox = UITheme.flat(
		UITheme.BG.lerp(UITheme.ACCENT, 0.22), 6, 4, 2, UITheme.ACCENT)
	var fresh: Array = []
	for row in range(dims.y):
		for col in range(1, dims.x + 1):
			var cell := PanelContainer.new()
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.position = _cell_pos(row, col)
			cell.size = Vector2(_cell, _cell)
			var is_new: bool = grew and (col > was.x or row >= was.y)
			cell.add_theme_stylebox_override("panel", new_style if is_new else empty_style)
			_cell_layer.add_child(cell)
			if is_new:
				fresh.append(cell)
	if not fresh.is_empty():
		_pulse_new_ground(fresh, empty_style)

# Breathe the just-appeared cells a couple of times, then settle them into the
# ordinary backdrop. Purely a "look here, this is new" cue — the cells are
# already fully functional ground.
func _pulse_new_ground(cells: Array, settled: StyleBox) -> void:
	if not is_inside_tree():
		return
	for cell: PanelContainer in cells:
		cell.modulate = Color(1, 1, 1, 0.25)
		var t: Tween = cell.create_tween()
		t.set_loops(3)
		t.tween_property(cell, "modulate:a", 1.0, 0.32).set_trans(Tween.TRANS_SINE)
		t.tween_property(cell, "modulate:a", 0.35, 0.32).set_trans(Tween.TRANS_SINE)
		t.chain().tween_callback(func():
			if is_instance_valid(cell):
				cell.modulate.a = 1.0
				cell.add_theme_stylebox_override("panel", settled))

# How much taller than it is wide the hero's frame stands. The board used to draw
# the character's ICON here — a square token, made for the round in-world avatar
# the combat build put on a tile — and squeezing the FULL portrait into that box
# letterboxes it down to a stamp with air above and below.
#
# So the frame takes the portrait's shape instead: the same width it always had,
# and half again in height. The width is the constrained axis (it is the board's
# row, shared with grid_cols() cells and the off-field lane) and the height is
# free — the board is taller than the hero either way, so the column grows into
# room the row already had rather than pushing the page down.
const HERO_ASPECT: float = 1.5

# How much wider than a cell the portrait stands, and the width it never drops
# under however tight the board gets.
#
# It used to be the cell exactly, floored at 64 — the hero was the same size as
# one square of ground. That is the wrong rank for it: the portrait is the one
# picture of WHO the run is, it is looked at more than any single cell, and at
# 64px on a 7x7 board it was smaller than the enemies walking at it. It scales
# with the cells still (a portrait that ignored them would read as a mistake
# rather than as scale) — just half again as big, and floored where a face is
# still a face.
const HERO_SCALE: float = 1.3
const HERO_MIN: int = 100

# What the hero column spends on everything that is NOT the portrait: the shield
# row over it, the status strip and the Health line under it, their separations
# and the frame's own padding. Used to keep the portrait from making the panel
# taller than the ground beside it — see below.
const HERO_CHROME: int = 84

func _scale_hero() -> void:
	if _hero_icon == null:
		return
	var side: int = maxi(int(_cell * HERO_SCALE), HERO_MIN)
	var height: int = roundi(side * HERO_ASPECT)
	# NEVER TALLER THAN THE FIELD IT STANDS BESIDE. The portrait is in a row with
	# the grid, so a hero taller than the whole board is a hero that makes the panel
	# taller — and the panel's height is the page's, on a page fitted to 720p with a
	# handful of pixels spare. It binds on the SHARED budget (a shop or a row of
	# machines under the board, §7.4): the ground there is half its usual height and
	# a floored portrait beside it ran the page 19px over.
	var rows: int = maxi(GameLoop2.grid_rows(), 1)
	var room: int = rows * _cell + (rows - 1) * CELL_SEP - HERO_CHROME
	if height > room:
		height = maxi(room, 1)
		side = maxi(roundi(height / HERO_ASPECT), 1)
	_hero_icon.custom_minimum_size = Vector2(side, height)
	if _hero_badge != null:
		var edge: float = maxf(roundf(side * HERO_BADGE), HERO_BADGE_MIN)
		_hero_badge.size = Vector2(edge, edge)
		_hero_badge.position = Vector2(-4, -4)

# Top-left of grid cell (`row`, `col`) inside the board (0-based row, 1-based col).
func _cell_pos(row: int, col: int) -> Vector2:
	return Vector2((col - 1) * _cell_step, row * _cell_step)

# Pixel size of a footprint `cols` wide and `rows` tall, gutters included — the
# rect an enemy's art is drawn across.
func _span_size(rows: int, cols: int) -> Vector2:
	return Vector2(cols * _cell + (cols - 1) * CELL_SEP,
		rows * _cell + (rows - 1) * CELL_SEP)

# --- the amulet-pressure strip (§7.4) --------------------------------------
#
# The one thing a player has to understand about this board is that it fills
# faster the closer the run gets to the Amulet: every game that ends stands new
# bodies up at the back. So it is not a tooltip and not a number in a HUD row —
# it is a strip across the top of the board itself, in the band's own colour,
# saying the pressure, the ladder it sits on, and the distance that put it
# there, with the difficulty tier in the small print under it.

# THE LADDER IS A SEGMENTED BAR, NOT GLYPHS. It was ▮/▯, and the hollow ▯ is
# exactly the shape a missing character renders as — on a stream, an empty
# ladder read as a broken font. Drawn segments cannot be mistaken for one: lit in
# the band's colour up to the pressure, dark past it.
const RUNG_W := 18
const RUNG_H := 10
# The narrowest the end-of-game price wraps to when the board shares its column
# with a shop and there is no room for it on one line beside the small print.
const SPAWN_PRICE_MIN_W := 120.0

func _build_pressure_bar() -> Control:
	_pressure_panel = HoverPanel.new()
	# ONE AREA, TWO LINES: DIFFICULTY (the owner, 23 Oct 2026). It was "AMULET
	# PRESSURE" over a small-print row that carried the tier, the boss count, the
	# hops and the location as six labels of equal weight. Now:
	#   line 1  DIFFICULTY · the tier and its four-step ladder · the location
	#   line 2  when the next boss comes · how far the Amulet is, and its pressure
	#           ladder · what ending this game costs, on the right
	# The pressure is still its own ladder (it is a different axis from the tier,
	# and the one the player steers), it just no longer names the whole strip.
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	_pressure_panel.add_child(lines)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UITheme.GAP)
	lines.add_child(head)

	_pressure_turns = Label.new()
	_pressure_turns.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	_pressure_turns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_pressure_turns)

	# The tier. Still named `_size_label` for the tests that know it; it said
	# "▦ 4×4 · Low" once, and then "Low difficulty" in the small print.
	_size_label = Label.new()
	_size_label.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	_size_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_size_label)

	# The tier's own ladder: Low, Medium, High, Insane, lit up to where the run is.
	var tiers := HBoxContainer.new()
	tiers.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	tiers.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tier_rungs.clear()
	for i in range(RunDifficulty.MAX_TIER + 1):
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(RUNG_W, RUNG_H)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tiers.add_child(pip)
		_tier_rungs.append(pip)
	head.add_child(tiers)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(spacer)

	# THE SHOP BAR (§19.10), on the difficulty's line (the owner, 11 Nov 2026: "put
	# shop bar in difficulty area"). It is filled by the bodies that fall on this
	# board, so it is read here beside what stands them up, and it is a METER here
	# — the way INTO a shop is the 🛒 button on the offering, between games. The
	# page builds the chip and owns it (Overworld2._build_shop_bar_chip); the board
	# only keeps the place.
	# THE TILE VIEW'S CHIP (the owner, 16 Dec 2026): hover it, or hold Ctrl, and
	# the board shows its ground clearly (see `set_tile_view`).
	head.add_child(_build_tile_view_chip())

	shop_bar_slot = HBoxContainer.new()
	shop_bar_slot.name = "ShopBarSlot"
	shop_bar_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(shop_bar_slot)
	if shop_bar != null and is_instance_valid(shop_bar) and shop_bar.get_parent() == null:
		shop_bar_slot.add_child(shop_bar)

	# THE LOCATION (docs/locations-design.md §6), on the difficulty's own line,
	# since the two change at the same moment. It answers its own hover and its
	# own click; hidden while the run has none.
	_location_chip = LocationChip.new()
	_location_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_location_chip.opened.connect(func(): location_requested.emit())
	head.add_child(_location_chip)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", UITheme.GAP)
	lines.add_child(row2)

	# The small print, flowing so a narrow column takes a second line instead of
	# a wider minimum.
	var small := HFlowContainer.new()
	small.add_theme_constant_override("h_separation", UITheme.GAP_SNUG)
	small.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	small.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(small)
	_pressure_small = small

	_boss_count = Label.new()
	_boss_count.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	small.add_child(_boss_count)
	small.add_child(_strip_dot())

	_pressure_why = Label.new()
	_pressure_why.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	small.add_child(_pressure_why)

	# The Amulet pressure's ladder: one pip per body the road alone can stand up
	# at the end of a game. Filled up to where the run stands, and empty out in
	# the wilds, which is the reading that matters: finish a game there with a
	# body down and nothing walks on.
	var ladder := HBoxContainer.new()
	ladder.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	ladder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pressure_rungs.clear()
	for i in range(RunDifficulty.MAX_PRESSURE):
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(RUNG_W, RUNG_H)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ladder.add_child(pip)
		_pressure_rungs.append(pip)
	small.add_child(ladder)

	# THE WARNING (§3.2, §19.6): shown only while the next spawn is a difficulty up
	# and a game is in play — the one moment a LOST RUN can bring a boss on mid-
	# game. It TAKES THE SMALL PRINT'S PLACE while it is up rather than adding a
	# line: the page is fitted to a 720p window to the pixel, and the small print
	# is all on the strip's hover card.
	_boss_warning = Label.new()
	_boss_warning.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	_boss_warning.add_theme_color_override("font_color", UITheme.DANGER)
	_boss_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_boss_warning.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boss_warning.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_warning.visible = false
	row2.add_child(_boss_warning)

	# WHAT ENDING THIS GAME COSTS (§19.8), at the right-hand end of the second
	# line: the one number on the strip that changes with what you do in the game
	# in play. Wraps rather than widening the board: an HBox's minimum is the sum
	# of its labels, and that sum is what once pushed the board off the page.
	_spawn_price = Label.new()
	_spawn_price.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	_spawn_price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# It takes the width it needs and no more, so the small print beside it keeps
	# to one line; it only wraps when the board is too narrow for both, and then
	# no narrower than SPAWN_PRICE_MIN_W.
	_spawn_price.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_spawn_price.size_flags_horizontal = Control.SIZE_SHRINK_END
	_spawn_price.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row2.add_child(_spawn_price)
	return _pressure_panel

func _strip_dot() -> Label:
	var dot := Label.new()
	dot.text = "·"
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	dot.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
	return dot

# Repaint the strip from the loop. Everything on it is derived — the pressure,
# the rung, the hop count, the board's dimensions — so there is nothing to keep
# in sync by hand.
func _refresh_pressure() -> void:
	if _pressure_turns == null:
		return
	var pressure: int = GameLoop2.pressure()
	var hops: int = GameLoop2.hops_to_amulet()
	var band: Color = RunDifficulty.band_color(pressure)

	var tier: int = RunDifficulty.current_tier()
	var tier_col: Color = UITheme.rarity_color(tier)
	# The panel wears the PRESSURE's band, as it always has: Doorstep red is the
	# one colour on the strip that has to be noticed from across the page.
	_pressure_panel.add_theme_stylebox_override("panel",
		UITheme.flat(band.lerp(UITheme.BG, 0.82), 6, 6, 1, band.lerp(UITheme.BG, 0.45)))
	_pressure_turns.text = "DIFFICULTY"
	_pressure_turns.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_size_label.text = RunDifficulty.tier_name(tier)
	_size_label.add_theme_color_override("font_color", tier_col)
	for i in range(_tier_rungs.size()):
		var tp: Panel = _tier_rungs[i]
		var on: bool = i <= tier
		tp.add_theme_stylebox_override("panel", UITheme.flat(
			UITheme.rarity_color(i) if on else Color(UITheme.WELL, 0.85), 2, 0, 1,
			UITheme.rarity_color(i).lerp(Color.WHITE, 0.2) if on else tier_col.lerp(UITheme.BG, 0.5)))
	_pressure_why.add_theme_color_override("font_color", band)

	for i in range(_pressure_rungs.size()):
		var pip: Panel = _pressure_rungs[i]
		var lit: bool = i < pressure
		pip.add_theme_stylebox_override("panel", UITheme.flat(
			band if lit else Color(UITheme.WELL, 0.85), 2, 0, 1,
			band.lerp(Color.WHITE, 0.2) if lit else band.lerp(UITheme.BG, 0.5)))

	# WHY it's that number. Without the hop count the pressure reads as a random
	# difficulty spike rather than as the price of the route the player chose.
	# Counted to the GOAL: the start, on Fracture 10's walk home (§7.5 of
	# docs/fracture-design.md), where the pressure ladder counts down to it.
	var goal: String = "Home" if GameState.carrying_amulet else "Amulet"
	if hops < 0:
		_pressure_why.text = "No route to %s" % GameState.goal_word()
	elif hops == 0:
		_pressure_why.text = "Standing ON %s (%s)" % [GameState.goal_word(),
			RunDifficulty.band_name(pressure)]
	else:
		_pressure_why.text = "%s %s (%s)" % [goal,
			Plural.count(hops, "hop"), RunDifficulty.band_name(pressure)]

	var price: Dictionary = GameLoop2.end_of_game_price()
	var owed: int = int(price["bodies"])
	var why_free: String = String(price["why"])
	if owed > 0:
		_spawn_price.text = "☠ +%d when this game ends" % owed
		_spawn_price.add_theme_color_override("font_color", UITheme.DANGER)
	elif why_free != "":
		_spawn_price.text = "☠ none when this game ends"
		_spawn_price.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	else:
		_spawn_price.text = ""        # between games: nothing in play to end
	# FRACTURE 8's price (docs/fracture-design.md §3): the board takes a turn when
	# a game is beaten or escaped, so it is part of what ending this one costs.
	# Short, because this label shares the headline with the pressure.
	if _spawn_price.text != "" and Fracture.extra_turn():
		_spawn_price.text += " · +1 turn"
		_spawn_price.add_theme_color_override("font_color", UITheme.DANGER)
	_spawn_price.visible = _spawn_price.text != ""
	var font: Font = _spawn_price.get_theme_font(&"font")
	var want: float = font.get_string_size(_spawn_price.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		_spawn_price.get_theme_font_size(&"font_size")).x if _spawn_price.visible else 0.0
	_spawn_price.custom_minimum_size.x = minf(ceilf(want), SPAWN_PRICE_MIN_W) if _height_budget == FIELD_HEIGHT_BUDGET_SHARED else ceilf(want)

	var to_boss: int = RunDifficulty.spawns_to_boss(GameState.spawn_events)
	_boss_count.text = ("Boss on the next spawn" if to_boss == 1
		else "Boss in %d spawns" % to_boss)
	_boss_count.add_theme_color_override("font_color",
		UITheme.DANGER if to_boss == 1 else UITheme.TEXT_DIM)

	# THE CARD IS THREE SHORT LINES (the owner, 23 Oct): when the boss comes, what
	# ending this game costs, and how far the Amulet is — the same three things the
	# strip shows, in the same words. `_pressure_ladder_text` still carries the
	# ladder for anything that wants the long form.
	var acts: String = ("Every game that ends here stands up %s at the back"
		% RunDifficulty.bodies_text(pressure))
	var ladder_tip: String = ("%s.\n"
		+ "Only losing a run moves the board: the front column strikes, the rest "
		+ "step closer.\n\n%s\n\nGames nearer the Amulet fill the board faster.") % [acts, RunDifficulty.ladder_text(pressure)]
	var lines: Array = [_boss_count.text, _spawn_tip(owed, why_free, pressure),
		_pressure_why.text]
	if Fracture.extra_turn():
		lines.append("Fracture %d: +1 enemy turn when a game is beaten or escaped"
			% Fracture.level())
	HoverCard.attach(_pressure_panel, {
		"title": "Difficulty: %s" % RunDifficulty.tier_name(tier),
		"accent": tier_col,
		# The Pressure here, named, so its keyword card comes up on a rest.
		"subtitle": "Pressure: %s per game" % RunDifficulty.bodies_text(pressure),
		"lines": lines,
		"keywords": true,
	})
	# The two labels inside it are MOUSE-TRANSPARENT so the panel owns the hover —
	# a card that changed shape depending on which word of the strip the cursor
	# landed on would read as three different cards.
	for l in [_pressure_turns, _pressure_why, _spawn_price, _boss_count]:
		(l as Label).mouse_filter = Control.MOUSE_FILTER_IGNORE
		(l as Label).tooltip_text = ""
	_pressure_ladder_text = ladder_tip

	_boss_warning.text = boss_warning_text()
	_boss_warning.visible = _boss_warning.text != ""
	_pressure_small.visible = not _boss_warning.visible

	_size_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _location_chip != null:
		_location_chip.refresh()
	_hold_small_print_on_one_row()

# THE SMALL PRINT KEEPS TO ONE ROW WHILE A PANEL SHARES THE COLUMN. The row flows
# so a narrow board takes a second line rather than a wider minimum, and on its
# own column that is right. But a shop or the machines under the board drop it to
# FIELD_HEIGHT_BUDGET_SHARED, and at that cell size the board's width is the
# hero's shield row plus a 4x4 of small cells: 406px with five shields, 369px
# with three. At 369 "Amulet 5 hops away — Distant · boss in 2 spawns · Low
# difficulty" no longer fits, takes a second line, and the 20px it adds is 17px
# more than the page has with a shop on it, so whether the page fitted a 720p
# window came down to which character the run had dealt. The panel underneath
# already holds the column wider than any board this reserves (the shop is 538),
# so the reserve costs the page no width; it is capped at the field's own width
# budget all the same, so a line that long still wraps rather than widening the
# column.
func _hold_small_print_on_one_row() -> void:
	var want: float = 0.0
	if _height_budget == FIELD_HEIGHT_BUDGET_SHARED:
		var shown: int = 0
		for c in _pressure_small.get_children():
			if c is Control and (c as Control).visible:
				want += (c as Control).get_combined_minimum_size().x
				shown += 1
		want += _pressure_small.get_theme_constant("h_separation") * maxi(0, shown - 1)
		want = minf(ceilf(want), float(FIELD_WIDTH_BUDGET))
	_pressure_small.custom_minimum_size.x = want

# The warning above the grid while a lost run could bring the next boss on, or ""
# (§3.2): the next spawn is a difficulty up and a game is in play. Names the
# chance the next lost run spawns, Luck included. The "can't spawn it" line is for
# a ladder whose rung is 0% — no authored rung is now that a game's first lost run
# costs 25%, but a test's disarmed ladder is, and the line must not lie there.
func boss_warning_text() -> String:
	if not GameLoop2.lost_run_may_bring_boss():
		return ""
	var pct: int = roundi(GameLoop2.lost_run_spawn_chance() * 100.0)
	if pct <= 0:
		return "⚠ Next spawn brings a BOSS — your next lost run can't spawn it."
	return "⚠ Next spawn brings a BOSS — a lost run now has a %d%% chance." % pct

# What ending this game costs, in one short line for the hover card — with the
# reason when it costs nothing, and the standing rate between games.
func _spawn_tip(owed: int, why_free: String, pressure: int) -> String:
	if owed > 0:
		return "+%s when this game ends" % RunDifficulty.bodies_text(owed)
	if why_free != "":
		return "No enemies when this game ends: %s" % why_free
	return "+%s when a game ends" % RunDifficulty.bodies_text(pressure)

# The combat verbs live with the combat: Push and Bomb sit on a toolbar attached to
# the battlefield. ARM FIRST, THEN AIM — press the verb, the bodies it can reach
# light up, and the next click is the target. Each button explains why it's
# unavailable (no charge, nothing on the board) rather than vanishing, so the rules
# stay visible.
func _build_battle_toolbar() -> Control:
	# Flowing for the same reason the pressure strip is: the hint and the two verbs
	# can add up to more than the board is wide, and as an HBox that sum became the
	# panel's minimum width and pushed the board off the page.
	var bar := HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", UITheme.GAP)
	bar.add_theme_constant_override("v_separation", UITheme.GAP_TIGHT)

	# Empty and hidden until a verb is armed (see refresh) — the toolbar is the
	# verbs, and an instruction about clicking is not one of them.
	_hint_label = Label.new()
	_hint_label.text = ""
	_hint_label.visible = false
	_hint_label.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	_hint_label.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	bar.add_child(_hint_label)

	# PUSH AND BOMB ARE NOT HERE ANY MORE (the owner, 11 Nov 2026): they stand
	# under the player's portrait as an icon and a number each (`_build_hero_verbs`).
	# The Fallen moved too, into the run's History (RunLogScreen's second tab).
	# What is left on this bar is the hint and the Cancel of an armed item, so the
	# bar is hidden outright whenever neither is showing (`refresh_toolbar`).
	# The armed ITEM's way out. Hidden the rest of the time rather than greyed:
	# this toolbar is an HFlowContainer inside a board that fits its page to about
	# ten spare pixels (see refresh_toolbar), and a fourth permanent button wraps
	# it onto a second row. An item is armed for a few seconds at a time, and those
	# are the only seconds this needs to exist.
	aim_btn = HoverButton.new()
	aim_btn.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	aim_btn.visible = false
	# One Cancel for whichever ground-aiming verb is up — the button stands in the
	# same place for both, so it disarms whichever one put it there.
	aim_btn.pressed.connect(cancel_aim)
	bar.add_child(aim_btn)
	return bar

# --- the armed aim -----------------------------------------------------------
#
# Every verb is ARMED first and AIMED second (see `_aim`), and the board says what
# it may be pointed at by LIGHTING it rather than by printing an instruction:
# `armed_targets` and `target_cells` are what the board is drawn against, and
# `click_enemy` / `_click_cell` are where the click lands, each one `match` on the
# use rather than one branch per field.

# What is armed, or &"" for nothing.
func aim_use() -> StringName:
	return StringName(_aim.get("use", &""))

# Whether a verb is waiting to be pointed at something.
func is_aiming() -> bool:
	return not _aim.is_empty()

# Arm `aim` ({"use": …} and its payload), putting away whatever was armed. False
# when a pick is under way: that is a use waiting on an answer, and a Bomb pressed
# over it would strand the screen that asked.
func arm(aim: Dictionary) -> bool:
	if aim_use() == &"pick" and StringName(aim.get("use", &"")) != &"pick":
		return false
	disarm(false)
	_aim = aim
	push_target = 0
	refresh()
	return true

# Put the armed verb away UNSPENT. A piece of loot goes back to the screen that
# armed it (`loot_throw_cancelled`), which shows the same choice again. A pick is
# not put away here — the use that asked is waiting on it, so it ends only with its
# answer (`end_body_pick`).
func disarm(redraw: bool = true) -> void:
	if _aim.is_empty() or aim_use() == &"pick":
		return
	var was: Dictionary = _take_aim()
	if StringName(was.get("use", &"")) == &"loot":
		loot_throw_cancelled.emit(was.get("entry", {}), _loot_aim_index(was))
	if redraw:
		refresh()

# Take the armed verb off the board because it LANDED, and hand it back: what it
# costs and whether it works are the overworld's, and a board still holding a spent
# verb would be one press from firing it twice.
func _take_aim() -> Dictionary:
	var was: Dictionary = _aim
	_aim = {}
	return was

# THE ONE VALIDITY CHECK, asked before anything is drawn against the aim. A verb
# whose charges ran out, a relic sold or emptied, a bottle with no legal square
# left: none of them is armed any more.
#
# A cleared board disarms a BODY-aimed item and not a tile-aimed one or a throw:
# ground is still there when the last follower dies, and Red Candle down an empty
# column or Fire in front of an empty stack is a perfectly good use (§17, §4.2).
func _check_aim() -> void:
	match aim_use():
		&"push":
			if GameState.push <= 0:
				_take_aim()
		&"bomb":
			if GameState.bombs <= 0:
				_take_aim()
		&"item":
			var item: ItemData = aiming_item
			if not GameState.can_fire_item(item):
				_take_aim()
			elif item.target_kind() == &"tile":
				if aim_cells(item).is_empty():
					_take_aim()
			elif GameLoop2.stack.is_empty():
				_take_aim()
		&"loot":
			# A CARRIED piece that has left the pack while it was being aimed — put
			# down, binned, eaten — is not in your hand any more, and the aim goes
			# with it. Asked by IDENTITY (`_loot_aim_index`), as a slot number kept
			# from the arming would now name whatever slid into the gap.
			var gone: bool = _loot_aim_carried(_aim) and _loot_aim_index(_aim) < 0
			if gone or aim_cells(throw_request()).is_empty():
				var was: Dictionary = _take_aim()
				loot_throw_cancelled.emit(was.get("entry", {}), _loot_aim_index(was))

# --- the uses, as the overworld and the toolbar arm them --------------------

# Push: click a body, then pick one of the arrows that appear on it.
func begin_push() -> void:
	if push_mode or GameState.push <= 0:
		return
	arm({"use": &"push"})

func cancel_push() -> void:
	if push_mode:
		disarm()

func toggle_push_mode() -> void:
	if push_mode:
		cancel_push()
	else:
		begin_push()

# Bomb: the next square (or body) clicked is where it goes off.
func begin_bomb() -> void:
	if bomb_mode or GameState.bombs <= 0:
		return
	arm({"use": &"bomb"})

func cancel_bomb() -> void:
	if bomb_mode:
		disarm()

func toggle_bomb_mode() -> void:
	if bomb_mode:
		cancel_bomb()
	else:
		begin_bomb()

# An ITEM (Staff of Flame, Red Candle): the next body — or, for a tile-aimed one,
# the next square inside its authored reach — is where it goes off. False when there
# is nothing to point it at, so the caller can say so rather than arming a picker
# over an empty field.
func begin_item_aim(item: ItemData) -> bool:
	if item == null:
		return false
	if item.target_kind() == &"tile":
		if aim_cells(item).is_empty():
			return false
	elif GameLoop2.stack.is_empty():
		return false
	return arm({"use": &"item", "item": item})

func cancel_item_aim() -> void:
	if aiming_item != null:
		disarm()

# A PIECE OF LOOT: the next square clicked is where the bottle lands, the wand is
# pointed, the weapon swings or the card is played. `piece` is the PACK'S OWN
# Dictionary it will be spent out of, or {} for a loose piece — the piece, not its
# slot number, because the pack can change while the player aims and a kept index
# would then name its neighbour (`_loot_aim_index`). It aims at ground, so an empty
# board is no obstacle (§4.2); what it needs is a legal square, which a weapon's or
# a wand's own Aim may fence (`throw_request`).
#
# NO CONFIRMATION FOLLOWS THE CLICK (decision #27): arming and clicking are two
# deliberate acts, and a dialog between them would sit in front of the fastest
# board verb in the game.
#
# NOR FOR A PIECE ALREADY GONE (the play bot, 10 Dec 2026). A use screen can be
# open on a piece that has since left the pack (two screens on one wand, the first
# zap using it up). Armed anyway, the redraw below would put the aim away at once
# (`_check_aim`), before the page had noted which screen waits on it, and that
# screen would hide itself to wait for a click that never comes.
func begin_loot_throw(entry: Dictionary, piece: Dictionary = {}) -> bool:
	if entry.is_empty() or aim_cells(throw_request(entry)).is_empty():
		return false
	if not piece.is_empty() and GameState.loot_index_of(piece) < 0:
		return false
	return arm({"use": &"loot", "entry": entry.duplicate(true), "piece": piece})

# Whether a loot aim was armed on a piece from the pack (not a loose one).
static func _loot_aim_carried(aim: Dictionary) -> bool:
	return not (aim.get("piece", {}) as Dictionary).is_empty()

# Where a loot aim's piece sits in the pack NOW, or -1 — loose, or gone.
static func _loot_aim_index(aim: Dictionary) -> int:
	return GameState.loot_index_of(aim.get("piece", {})) if _loot_aim_carried(aim) else -1

func cancel_loot_throw() -> void:
	if not throwing_loot.is_empty():
		disarm()

# A PICK OF BODIES (OwnedPick.gd): Scare Monster's "which to Stun". Armed and ended
# by the overworld, which owns the pick and the screen waiting on it.
func begin_body_pick(pick) -> bool:
	if pick == null:
		return false
	return arm({"use": &"pick", "pick": pick})

func end_body_pick() -> void:
	if aim_use() == &"pick":
		_take_aim()
		refresh()

# What the toolbar's one Cancel calls, so the button does not have to know which
# verb it is cancelling.
func cancel_aim() -> void:
	disarm()

# --- what the armed aim lights, and what it says ----------------------------

# The bodies an armed verb could actually land on, as instance handles. Empty
# when nothing is armed — this is what the board lights up, and it is the whole
# of the instruction the player gets.
#
# EVERY body on the board for a verb that aims at bodies, with no exceptions: the
# enemy of the game in play is a follower like any other (GameLoop2.arrivals), and
# a boss is included — the damage bounces off it, but that is the only way to leave
# Sticky Bombs' Web under it, and a push moves it like anything else. A pick lights
# its own candidates. Ground-aimed uses (a tile item, a piece of loot) light no
# bodies, so a click on one still reads its card and a picker for the floor cannot
# hijack the board.
func armed_targets() -> Array:
	var out: Array = []
	match aim_use():
		&"":
			return out
		&"loot":
			return out
		&"item":
			if aiming_item.target_kind() == &"tile":
				return out
		&"pick":
			for entry in GameLoop2.stack:
				var pi: int = int(entry.get("instance", 0))
				if body_pick.candidate_for(pi) != null:
					out.append(pi)
			return out
	for entry in GameLoop2.stack:
		var inst: int = int(entry.get("instance", 0))
		if inst > 0:
			out.append(inst)
	return out

# What the toolbar strip says while a verb is armed: the verb, because THAT is the
# thing the board cannot show on its own — the lit cells say where you may click,
# not what will happen when you do. "" when nothing is armed: the strip says
# nothing then, rather than captioning a board that can speak for itself.
func aim_hint() -> String:
	match aim_use():
		&"push":
			return "%s Push — click a body:" % PUSH_GLYPH
		&"bomb":
			return "✸ Bomb — click a square:"
		&"item":
			# The relic's own name: the pack it was armed from is a scroll away.
			return "%s:" % aiming_item.display_name
		&"loot":
			# The piece's own name, which for an UNKNOWN potion or wand is its colour
			# or material — the word the player is about to learn — and its own verb:
			# a wand is zapped, never thrown (docs/wands-design.md §4.2).
			return "%s %s %s:" % [LootSystem.glyph(throwing_loot), _aim_verb(throwing_loot),
				LootSystem.display_name(throwing_loot)]
		# A PICK SAYS NOTHING HERE: its own banner (OwnedPick) reads "Click 1 enemy on
		# the board to remove" and carries the way out, and the strip saying it a
		# second time pushed the board down a row to do it.
	return ""

# The CELLS a ground-aimed thing could be pointed at right now: every square of
# the board inside the columns it authored, or every square when it authored no
# fence. This is both what the board lights up and what it accepts a click on, so
# the highlight and the rule are the same list.
#
# WIDENED PAST ItemData RATHER THAN FORKED (potions-design.md §4.2). It takes
# either an `ItemData` (Red Candle) or an AIM REQUEST — `{target_kind, col_min,
# col_max}`, which is what a thrown potion produces — because one highlight rule
# and one accepted-click rule is the whole reason this function exists. A second
# copy for the second kind of thing that aims at ground is a second place for the
# two to drift.
func aim_cells(what) -> Array:
	var req: Dictionary = _aim_request(what)
	if String(req.get("target_kind", "")) != "tile":
		return []
	# A request that already names its squares (a weapon's Aim, WeaponSystem.aim_cells).
	if req.has("cells"):
		return (req["cells"] as Array).duplicate()
	var lo: int = int(req.get("col_min", 0))
	var hi: int = int(req.get("col_max", 0))
	if lo <= 0:
		lo = 1
	if hi <= 0:
		hi = GameLoop2.grid_cols()
	var out: Array = []
	for col in range(maxi(1, lo), mini(hi, GameLoop2.grid_cols()) + 1):
		for row in range(GameLoop2.grid_rows()):
			out.append(Vector2i(col, row))
	return out

# The aim request for whatever was handed in: an item's own authored reach, a
# request passed through unchanged, or the empty one for anything else (which
# lights nothing up).
#
# A THROWN POTION HAS NO FENCE — every square of the board is a legal target,
# because the whole board is where a bottle can be thrown and the potion's own
# `area=` decides what it covers from there.
func _aim_request(what) -> Dictionary:
	if what is ItemData:
		var fence: Vector2i = (what as ItemData).target_columns()
		return {"target_kind": String((what as ItemData).target_kind()),
			"col_min": fence.x, "col_max": fence.y}
	if what is Dictionary:
		return what
	return {}

# The request a thrown piece of loot aims with. Its own function so the answer to
# "where may a bottle land" is written down once.
#
# A WEAPON IS FENCED BY ITS OWN `Aim` (docs/loot-passives.md §12): the front column,
# an enemy's squares, one column — WeaponSystem.aim_cells says which.
func throw_request(entry: Dictionary = throwing_loot) -> Dictionary:
	if WeaponSystem.is_weapon(entry):
		return {"target_kind": "tile", "cells": WeaponSystem.aim_cells(entry)}
	# A WAND IS FENCED BY ITS AIM TOO, once it is known (WandSystem.aim_cells).
	if LootSystem.is_wand(entry):
		return {"target_kind": "tile", "cells": WandSystem.aim_cells(entry)}
	# …and an aimed CARD by its own: a body's squares, or any square for a lane.
	if String(entry.get("type", "")) == "card":
		return {"target_kind": "tile", "cells": CardSystem.aim_cells(entry)}
	return {"target_kind": "tile", "col_min": 0, "col_max": 0}

# PUSH AND BOMB, UNDER THE PORTRAIT (the owner, 11 Nov 2026). No words: an icon
# and the count, and the hover carries the name, the picture and the number. One
# that has run out is not drawn at all — the same "only what you have" rule the
# verbs under the offering follow — except while it is armed, when it is the way
# back out.
#
# THE PUSH ICON: THE ARROW WITH MOTION LINES (the owner, 16 Dec 2026, off a sheet
# of six arrows drawn on this button; it was 💨), on every Push in the game — this
# button, its hover, the aim hint, the enemy card, the inventory and the frozen
# body's pill. Here it is drawn BIGGER than the count beside it (PUSH_GLYPH_SIZE,
# 20 to the count's 16): at the count's size its speed lines ran together. As a
# glyph in the button's text it could not be: the rogue rule snaps a button's
# text to Px437's 16 px, and the arrow fell back at that size whatever was asked.
#
# CENTRED ON THE INK (the owner: "make sure it's properly centered in the
# button"). The arrow and the count are each an InkText — text laid out by the
# shape it draws rather than by its font's line box — in a row centred on the
# plate. As a glyph in the button's own text the arrow sat 1.5 px low and the
# count 2 px high. So the button's own text is empty while the face is up, and
# is "✕" while Push is armed, when the face is hidden.
const PUSH_GLYPH := "➠"
const PUSH_GLYPH_SIZE := UITheme.FONT_TITLE
const InkText := preload("res://scripts/ui/InkText.gd")
var _push_face: HBoxContainer
var _push_glyph: Control      # an InkText
var _push_count: Control      # an InkText
const BOMB_GLYPH := "✸"
# The padding a verb button's plates carry (UITheme.flat's margin below).
const PUSH_PAD := 5

func _build_hero_verbs() -> Control:
	_hero_verbs = HBoxContainer.new()
	_hero_verbs.name = "HeroVerbs"
	_hero_verbs.alignment = BoxContainer.ALIGNMENT_CENTER
	_hero_verbs.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	push_btn = _hero_verb_button(UITheme.ACCENT)
	push_btn.pressed.connect(toggle_push_mode)
	_push_face = HBoxContainer.new()
	_push_face.name = "PushFace"
	_push_face.alignment = BoxContainer.ALIGNMENT_CENTER
	_push_face.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	_push_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_push_face.set_anchors_preset(Control.PRESET_FULL_RECT)
	_push_glyph = InkText.new()
	_push_glyph.name = "PushGlyph"
	_push_glyph.text = PUSH_GLYPH
	_push_glyph.add_theme_font_override("font", UITheme.glyph_font())
	_push_glyph.add_theme_font_size_override("font_size", PUSH_GLYPH_SIZE)
	_push_count = InkText.new()
	_push_count.name = "PushCount"
	# The face the button's own text is set in: Rogue's font at its crisp size
	# (UITheme.use_rogue), which an InkText — neither a Label nor a Button — is not
	# given by the rule.
	_push_count.add_theme_font_override("font", UITheme.rogue_font())
	_push_count.add_theme_font_size_override("font_size", UITheme.rogue_size(UITheme.FONT_TEXT))
	for part: Control in [_push_glyph, _push_count]:
		part.size_flags_vertical = Control.SIZE_FILL
		_push_face.add_child(part)
	_tint_push_face(false)
	push_btn.add_child(_push_face)
	# Whitens on hover, as a button's own text does.
	push_btn.mouse_entered.connect(func(): _tint_push_face(true))
	push_btn.mouse_exited.connect(func(): _tint_push_face(false))
	_hero_verbs.add_child(push_btn)
	bomb_btn = _hero_verb_button(UITheme.DANGER)
	bomb_btn.pressed.connect(toggle_bomb_mode)
	_hero_verbs.add_child(bomb_btn)
	return _hero_verbs

func _tint_push_face(hot: bool) -> void:
	var c: Color = Color.WHITE if hot else UITheme.ACCENT.lerp(Color.WHITE, 0.45)
	for part: Control in [_push_glyph, _push_count]:
		part.add_theme_color_override("font_color", c)

# What the Push button shows: "✕" while armed, else the arrow and the count.
# Public so a test can read it (the button's own text is empty under the face).
func push_face_text() -> String:
	if _push_face == null or not _push_face.visible:
		return push_btn.text
	return "%s %s" % [_push_glyph.text, _push_count.text]

# The face up with `count`, or down (armed: the button's own text says ✕). The
# plate is sized to the face: its ink, a gap, and the plates' padding either side
# plus a hair, at the Bomb button's height so the two stand level.
func _show_push_face(on: bool, count: int = 0) -> void:
	if _push_face == null:
		return
	_push_face.visible = on
	if not on:
		push_btn.custom_minimum_size = Vector2.ZERO
		return
	push_btn.text = ""
	_push_count.text = "%d" % count
	var face: Vector2 = _push_face.get_combined_minimum_size()
	var tall: float = bomb_btn.get_combined_minimum_size().y if bomb_btn != null else 0.0
	push_btn.custom_minimum_size = Vector2(
		face.x + 2 * (PUSH_PAD + UITheme.GAP_HAIR), maxf(tall, face.y + 2 * PUSH_PAD))

func _hero_verb_button(tint: Color) -> Button:
	var b := HoverButton.new()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	b.add_theme_color_override("font_color", tint.lerp(Color.WHITE, 0.45))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_stylebox_override("normal",
		UITheme.flat(tint.lerp(UITheme.BG, 0.72), 5, PUSH_PAD, 1, tint.lerp(UITheme.BG, 0.3)))
	for state in ["hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(state,
			UITheme.flat(tint.lerp(UITheme.BG, 0.5), 5, PUSH_PAD, 1, tint))
	return b

# The hover of one verb under the portrait: its name, its picture and how many
# are left, then what it does. Public so a test can read it.
func hero_verb_hover(verb: StringName) -> Dictionary:
	var is_bomb: bool = verb == &"bomb"
	var count: int = GameState.bombs if is_bomb else GameState.push
	var armed: bool = bomb_mode if is_bomb else push_mode
	var card: Dictionary = {
		"title": "%s  %s" % [BOMB_GLYPH if is_bomb else PUSH_GLYPH, "Bomb" if is_bomb else "Push"],
		"accent": UITheme.DANGER if is_bomb else UITheme.ACCENT,
		"subtitle": "%d left" % count,
	}
	var art: Texture2D = Cosmetics.glyph_texture(BOMB_GLYPH, Fracture.level()) if is_bomb else null
	if art != null:
		card["art"] = art
		card["title"] = "Bomb"
	if armed:
		card["lines"] = ["Armed. Click again to cancel."]
	elif is_bomb:
		# A bomb goes off on a SQUARE, whether or not anything is standing on it.
		# A boss is a legal target even though the damage bounces off it — that is
		# the only way to leave Sticky Bombs' Web under one.
		card["lines"] = ["Blow up any tile. An enemy there takes 1 damage; a boss takes none."]
	else:
		card["lines"] = ["Move one enemy 1 cell, or slide a frozen body as far as it goes."]
	return card

# --- the toolbar ------------------------------------------------------------

# Re-label and enable/disable the combat verbs for the current selection.
func refresh_toolbar() -> void:
	if push_btn == null:
		return
	# A charge spent elsewhere (or the last one spent here) disarms the verb — an
	# armed Push with nothing to spend is a board full of arrows that do nothing,
	# and an armed Bomb with none is a board lit up for a click that can't happen.
	_check_aim()
	# THE STRIP SAYS NOTHING UNTIL A VERB IS ARMED. It used to carry an instruction
	# ("Click an enemy:") and a readout of the last body clicked ("> Carcass (col
	# 3, row 2)") — a caption over a board that is perfectly able to speak for
	# itself, describing a selection that was usually just someone reading a card.
	# Armed, it still names the verb, because THAT is the thing the board cannot
	# show on its own: the lit cells say where you may click, not what will happen
	# when you do.
	if _hint_label != null:
		_hint_label.text = aim_hint()
		_hint_label.visible = _hint_label.text != ""
		_hint_label.add_theme_color_override("font_color", UITheme.ACCENT)

	# The armed item's Cancel, on screen only while one is aiming — and while it is,
	# it stands in the OTHER TWO VERBS' place rather than beside them. Three buttons
	# plus this one wrap this HFlowContainer onto a second row and push the bottom
	# of the board off the window, which is the whole reason the armed strings above
	# are kept shorter than the idle ones. Nothing is lost by hiding them: arming
	# Push or Bomb would put the item away anyway (begin_push / begin_bomb), so
	# while a relic is aiming they are two buttons whose only effect is to cancel
	# it, and Cancel is right there saying so.
	# A THROW borrows the same Cancel, and the same standing-in for the other two
	# verbs: the bottle is not spent while the picker is up, so backing out costs
	# nothing and the button has to say so.
	# A PICK stands the other verbs aside too (they could not be armed over it — see
	# `arm`) but has no Cancel: it is a question a use is waiting on, and its own
	# banner carries the Done.
	var armed_aside: bool = aim_use() in [&"item", &"loot", &"pick"]
	if aim_btn != null:
		aim_btn.visible = armed_aside and aim_use() != &"pick"
		if aiming_item != null:
			aim_btn.text = "✕  Cancel"
			aim_btn.tooltip_text = "Put %s away — nothing has been spent yet." \
				% aiming_item.display_name
		elif not throwing_loot.is_empty():
			aim_btn.text = "✕  Cancel"
			aim_btn.tooltip_text = "Put %s back in the pack — nothing has been spent yet." \
				% LootSystem.display_name(throwing_loot)
	if _toolbar != null:
		_toolbar.visible = (_hint_label != null and _hint_label.visible) \
			or (aim_btn != null and aim_btn.visible)
		_pressure_panel.modulate.a = 0.0 if _toolbar.visible else 1.0

	# An icon and a number; "✕" while armed, because the button is then the way
	# out. Gone at zero, and stood aside while an item or a throw is aiming (arming
	# either would only put that away, and its Cancel is on the bar saying so).
	push_btn.visible = not armed_aside and (GameState.push > 0 or push_mode)
	if push_mode:
		push_btn.text = "✕"
	_show_push_face(not push_mode, GameState.push)
	push_btn.disabled = not push_mode and GameState.push <= 0
	HoverCard.attach(push_btn, hero_verb_hover(&"push"))

	# BOMB IS ARMED, NOT FIRED. The press only arms it and the CLICK on a square
	# spends it, so the button gates on having a charge rather than a target.
	bomb_btn.visible = not armed_aside and (GameState.bombs > 0 or bomb_mode)
	bomb_btn.text = "✕" if bomb_mode else "%s %d" % [BOMB_GLYPH, GameState.bombs]
	Cosmetics.apply_glyph(bomb_btn)   # a worn bomb icon in place of the ✸
	bomb_btn.disabled = not bomb_mode and GameState.bombs <= 0
	HoverCard.attach(bomb_btn, hero_verb_hover(&"bomb"))
	if _hero_verbs != null:
		_hero_verbs.visible = push_btn.visible or bomb_btn.visible

# The stack entry for an instance, or {} when it's gone / nothing is selected.
func _stack_entry(instance: int) -> Dictionary:
	if instance <= 0:
		return {}
	for entry in GameLoop2.stack:
		if int(entry.get("instance", 0)) == instance:
			return entry
	return {}

# --- building the board, and repainting it ----------------------------------

# Build the battlefield once: the hero on the left, then a grid_cols() x grid_rows()
# grid of cells (col 1 = melee/front nearest the hero, col grid_cols() = spawn), then
# a slim off-grid overflow lane on the right. Cells are reused each refresh so the
# layout stays put; only their contents change.
func _build() -> void:
	add_theme_stylebox_override("panel", UITheme.panel_box(UITheme.BG, UITheme.BORDER, 10, 12, 1))
	# The view stacks the combat toolbar over the field itself, and hosts the FX
	# layer that floats damage numbers / sliding enemies above both.
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	add_child(outer)
	# THE AIM'S STRIP STANDS OVER THE DIFFICULTY PLATE, not under it. As a row of its
	# own it pushed the board down 48px the moment a throw was armed: the square the
	# player was about to click moved, and an 8-row board's bottom row went off the
	# page (30 Dec 2026). Both share one slot; the plate keeps its room and fades.
	var head := MarginContainer.new()
	head.name = "HeadSlot"
	outer.add_child(head)
	head.add_child(_build_pressure_bar())
	_toolbar = PanelContainer.new()
	_toolbar.name = "AimStrip"
	_toolbar.visible = false
	_toolbar.add_theme_stylebox_override("panel", UITheme.flat(UITheme.PANEL, 6, 5, 1, UITheme.ACCENT))
	var strip: Control = _build_battle_toolbar()
	strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_toolbar.add_child(strip)
	head.add_child(_toolbar)
	_battlefield = HBoxContainer.new()
	_battlefield.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	_battlefield.alignment = BoxContainer.ALIGNMENT_BEGIN
	outer.add_child(_battlefield)
	_reward_strip = HBoxContainer.new()
	_reward_strip.name = "RewardStrip"
	_reward_strip.alignment = BoxContainer.ALIGNMENT_CENTER
	_reward_strip.add_theme_constant_override("separation", UITheme.GAP)
	outer.add_child(_reward_strip)

	# Animation overlay: ghost sprites and damage numbers are parented here so they
	# can travel across cells without being clipped by a cell's own rect.
	_fx_layer = Control.new()
	_fx_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fx_layer)

	# Hero column.
	var hero_box := VBoxContainer.new()
	hero_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hero_box.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	hero_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Pips ABOVE the portrait: the hits you can still shrug off, in the same place
	# the damage numbers land, so a swing that a shield eats reads as the two
	# things meeting.
	_hero_shields = HBoxContainer.new()
	_hero_shields.alignment = BoxContainer.ALIGNMENT_CENTER
	# 5, not the 2 the glyph pips ran at: each temporary shield carries a clock that
	# overhangs its bottom-right corner, and at a tighter separation the badge sits
	# on the next shield along.
	_hero_shields.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	# STOP, so the row answers the hover: the sprites themselves ignore the mouse
	# (crisp_tex), and a container that passed would leave the only explanation of
	# what a shield does unreachable.
	_hero_shields.mouse_filter = Control.MOUSE_FILTER_STOP
	hero_box.add_child(_hero_shields)
	var hero_frame := HeroFrame.new()
	hero_frame.name = "HeroFrame"
	hero_frame.add_theme_stylebox_override("panel", UITheme.flat(UITheme.PANEL, 8, 8, 2, UITheme.ACCENT))
	_hero_frame = hero_frame
	_hero_icon = TextureRect.new()
	_hero_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_hero_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_hero_icon.mouse_filter = Control.MOUSE_FILTER_PASS
	hero_frame.add_child(_hero_icon)
	# The player's round badge rides the portrait's top-left corner. A child of
	# the TextureRect, which is not a container, so it sits where it is put and
	# shakes with the hero when a hit lands (_punch_hero).
	_hero_badge = CharacterBadge.new()
	_hero_badge.name = "CharacterBadge"
	_hero_icon.add_child(_hero_badge)
	hero_box.add_child(hero_frame)
	_scale_hero()
	# Statuses BETWEEN the portrait and the health, so the hero column reads
	# top-to-bottom as "hits you can take / who you are / what is riding you / what is
	# left of you" (§13). Hidden entirely when nothing is on the player.
	_hero_statuses = HBoxContainer.new()
	_hero_statuses.alignment = BoxContainer.ALIGNMENT_CENTER
	_hero_statuses.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	_hero_statuses.visible = false
	hero_box.add_child(_hero_statuses)
	_hero_hp = Label.new()
	_hero_hp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hero_hp.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	_hero_hp.add_theme_color_override("font_color", UITheme.DANGER.lerp(UITheme.TEXT, 0.35))
	hero_box.add_child(_hero_hp)
	hero_box.add_child(_build_hero_verbs())
	_battlefield.add_child(hero_box)

	# The board: a Control holding two stacked layers, sized to the grid. The lower
	# one is the backdrop — grid_rows() x grid_cols() empty panels, column 1 nearest
	# the hero — and the upper one is where enemies are positioned by hand, because
	# an enemy can span several cells and must be free to overlap its neighbours.
	_field = Control.new()
	_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_battlefield.add_child(_field)

	_cell_layer = Control.new()
	_cell_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cell_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_cell_layer)
	_rebuild_cells()

	# THE FLOOR AS A DROP TARGET: a piece dragged out of the pack and let go on a
	# free square is PUT DOWN there (§8.2). One layer over the whole grid rather
	# than a target per cell, because the answer is arithmetic on the position.
	# Above the backdrop and BELOW everything that can be clicked — the ground's
	# hovers, the bodies, the floor tokens are all mounted after it — and PASS, so
	# it never takes a click or a hover from anything; it only answers drops.
	_put_down_layer = Control.new()
	_put_down_layer.name = "PutDownLayer"
	_put_down_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_put_down_layer.mouse_filter = Control.MOUSE_FILTER_PASS
	_put_down_layer.set_drag_forwarding(Callable(), _can_put_down, _put_down)
	_field.add_child(_put_down_layer)

	# THE GROUND (§17): units, and the hover that reads whatever is on a cell.
	# BELOW the bodies, because that is where it is — a unit stands on the floor
	# and a body walks over it — and because tree order is input order here: an
	# enemy control mounted later gets the click first, so a hover region under it
	# only ever answers for ground nobody is standing on.
	_ground_layer = Control.new()
	_ground_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ground_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_ground_layer)

	_enemy_layer = Control.new()
	_enemy_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_enemy_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_enemy_layer)

	# TILE EFFECTS, above the bodies and hugging the BOTTOM EDGE of their cell.
	# Above, because a fire tile under a 2x2 would be a fire tile nobody can see;
	# a shallow strip at the foot of the cell, because the point is to read the
	# ground WITHOUT losing the body standing on it. Never clickable — it overlaps
	# the bodies, and a strip that ate their clicks would make the front row
	# unselectable exactly when it matters.
	_tile_layer = Control.new()
	_tile_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tile_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_tile_layer)

	# Stats ride above every body — it's the last layer added to the board, so it
	# draws last. Non-interactive, so it never steals a click from the enemy
	# underneath it.
	_badge_layer = Control.new()
	_badge_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_badge_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_badge_layer)
	_lift_layer = Control.new()
	_lift_layer.name = "LiftLayer"
	_lift_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lift_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_lift_layer)

	# WHAT THE LAST SWING HIT (GameLoop2.last_strike): every square it covered,
	# washed in the weapon's orange, and each strike numbered when there was more
	# than one — so a Lightning Ring the player never aimed still shows where it
	# went. Above the badges so it is seen; under the arrows, so it never covers
	# something that can be pressed. Never clickable.
	_strike_layer = Control.new()
	_strike_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_strike_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_strike_layer)
	# The flash of a swing (`_draw_last_strike`). Its own layer because `refresh`
	# empties the strike layer, and a use is followed by two or three refreshes: a
	# flash living there would be cut off by the repaint its own swing caused.
	_flash_layer = Control.new()
	_flash_layer.name = "StrikeFlash"
	_flash_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_flash_layer)

	# THE TILE VIEW (`set_tile_view`): every tile on the board drawn over its whole
	# square with its name, while the bodies above fade. Empty and hidden the rest
	# of the time, and never clickable, so the arrows below stay pressable.
	_tile_view_layer = Control.new()
	_tile_view_layer.name = "TileView"
	_tile_view_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tile_view_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tile_view_layer.visible = false
	_field.add_child(_tile_view_layer)

	# The push arrows go above even the badges — while the verb is armed they are
	# the only thing on the board that can be pressed, and an arrow half-hidden
	# under a health badge is an arrow that gets mis-clicked. Empty (and so
	# invisible and unclickable) whenever a push isn't being aimed.
	_arrow_layer = Control.new()
	_arrow_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_arrow_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.add_child(_arrow_layer)

	# Off-field lane: enemies with no cell to stand in — the overflow queue, and the
	# game you're currently playing, whose enemy only steps onto the grid once you
	# report the result.
	#
	# LANE BY LANE (the owner, Oct 2026). A waiting body stands to the right of the
	# lane it will walk into (its `row`, GameLoop2._place_on_spawn), so the column
	# is the field's height and centred the same way, and a token sits level with
	# its lane rather than in a stack. Hovering one lights the squares it wants.
	_offgrid_box = Control.new()
	_offgrid_box.name = "OffField"
	_offgrid_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_offgrid_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_offgrid_box.custom_minimum_size = Vector2(OFFGRID_TOKEN, _field_size().y)
	var off_lbl := Label.new()
	off_lbl.text = "off field"
	off_lbl.add_theme_font_size_override("font_size", UITheme.FONT_TINY)
	off_lbl.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	off_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	off_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	off_lbl.position = Vector2(-8, -18)
	off_lbl.size = Vector2(OFFGRID_TOKEN + 16, OFFGRID_LABEL_H)
	# HIDDEN, NOT TAKEN OUT, while nothing waits. It used to be detached from the
	# box between uses, and a node out of the tree is an orphan however it is held:
	# freeing the board left it behind (one per board ever built), and while the
	# board lived the play bot counted it as a leak (4 Dec 2026). The lane's
	# walkers only read children carrying an `instance` meta, so it stands among
	# the tokens harmlessly.
	off_lbl.visible = false
	_offgrid_box.add_child(off_lbl)
	_battlefield.add_child(_offgrid_box)
	_offgrid_label = off_lbl

# Repaint the battlefield from the current loop state: place each following enemy
# in its grid cell (by column = distance) and the off-grid queue in the side lane.
#
# It takes no argument. It used to take `show_current`, which drew the enemy of
# the game being played in its own accent — a washed fill, a heavier ring and a
# NOW PLAYING tag in the overflow lane. There is no such body (GameLoop2.arrivals):
# every enemy on this board is a follower on the same terms, and drawing one of
# them differently was the board arguing with its own rules.
# THE REWARD, UNDER THE GRID (the owner, 18 Nov 2026): what beating the game
# pays as things stand — its chests, drawn as the chest icon with the size's
# stars (the icon the Customization screen can swap), and the loot lying on the
# board, drawn as itself. GameLoop2.reward_preview does the arithmetic.
var _reward_strip: HBoxContainer = null
const REWARD_ART := 26

func _fill_reward_strip() -> void:
	if _reward_strip == null or not is_instance_valid(_reward_strip):
		return
	for c in _reward_strip.get_children():
		_reward_strip.remove_child(c)
		c.queue_free()
	var live: bool = GameLoop2.game_in_play and not GameLoop2.run_over
	_reward_strip.visible = live
	if not live:
		return
	var preview: Dictionary = GameLoop2.reward_preview()
	var head := Label.new()
	head.text = "Beat it:"
	head.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	head.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_reward_strip.add_child(head)
	# One badge per chest SIZE, with its count: "1 🎁★★" for a Medium.
	var counts: Dictionary = {}
	for size in preview.get("chests", []):
		counts[int(size)] = int(counts.get(int(size), 0)) + 1
	var sizes: Array = counts.keys()
	sizes.sort()
	sizes.reverse()
	for size in sizes:
		_reward_strip.add_child(_chest_badge(int(counts[size]), int(size), false))
	if int(preview.get("boss_chests", 0)) > 0:
		_reward_strip.add_child(_chest_badge(int(preview["boss_chests"]),
			Data.ChestSize.HUGE, true))
	var loot: Array = preview.get("loot", [])
	if not loot.is_empty():
		var n := Label.new()
		n.text = "+  %d" % loot.size()
		n.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
		n.add_theme_color_override("font_color", UITheme.TEXT)
		_reward_strip.add_child(n)
		for i in range(mini(loot.size(), 4)):
			var tex: Texture2D = LootSystem.art_texture(loot[i], false)
			if tex != null:
				_reward_strip.add_child(UITheme.crisp_tex(tex, REWARD_ART))
		var word := Label.new()
		word.text = "loot"
		word.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
		word.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		_reward_strip.add_child(word)
	_reward_strip.tooltip_text = "What beating this game pays as it stands: %s%s." % [
		Data.chest_sizes_text(preview.get("chests", [])),
		(", and %s off the board" % [Plural.count(loot.size(), "piece of loot", "pieces of loot")])
			if not loot.is_empty() else ""]

# One chest SIZE on the strip: its count, then the popup's own badge — the gift,
# its glow and its stars arced over it (ItemDropModal.gift_badge), compact.
func _chest_badge(count: int, size: int, boss: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	var n := Label.new()
	n.text = "%d" % count
	n.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	n.add_theme_color_override("font_color", UITheme.TEXT)
	n.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(n)
	var badge: Control = ItemDropModal.gift_badge("🎁", size, boss, true)
	row.add_child(badge)
	return row

func refresh() -> void:
	if _battlefield == null:
		return
	# Every body's damage, shield and pips read the Bolster auras of every other
	# body; a paint changes none of them, so they are found once for the paint
	# (GameLoop2.hold_auras).
	GameLoop2.hold_auras()
	_paint()
	GameLoop2.release_auras()

func _paint() -> void:
	_fill_reward_strip()
	# A crash the loop recorded outside a resolve. Deferred, because a resolve
	# refreshes the board and THEN calls animate_resolve in the same frame, which
	# takes the crashes for itself and plays them in their place in the sequence.
	if GameLoop2.has_crashes():
		_play_loose_crashes.call_deferred()
	# A verb that has run out of charges is not armed any more, whatever the last
	# click left set — asked here, before anything is drawn against it.
	_check_aim()
	# Who an armed verb could be pointed at, answered once and drawn against by
	# every body below (see _style_enemy_cell). Empty whenever nothing is armed.
	_armed = {}
	for inst in armed_targets():
		_armed[int(inst)] = true

	# Detaching the body the mouse is over fires its own mouse_exited, and that
	# handler reorders the layer being torn down. See _repainting.
	_repainting = true
	refresh_hero()

	# The pace the enemies below move at, and the size of the board they move on.
	_refresh_pressure()

	# The backdrop only changes when the board does (a difficulty step, or a
	# Mine-r Construction), so this is a no-op on all but the refresh that
	# follows one — and on that one it also lights up the ground that just
	# appeared (see _rebuild_cells).
	_rebuild_cells()

	# Clear the overlays and the overflow lane; the backdrop panels are static.
	for layer in [_ground_layer, _tile_layer, _enemy_layer, _badge_layer, _lift_layer,
			_strike_layer, _arrow_layer]:
		for c in layer.get_children():
			layer.remove_child(c)
			c.queue_free()
	_enemy_nodes.clear()
	# The paint callables close over the frames of nodes that have just been freed,
	# so they go with them; the bodies below register fresh ones. `_highlighted`
	# does NOT reset — a checklist row the mouse is still on wants its enemies lit
	# on the other side of a repaint too.
	_repaint_fns.clear()
	_hovered_instance = 0
	# DETACHED as well as freed, exactly like the two layers above: queue_free
	# alone leaves the old token in the tree until the end of the frame, and
	# capture_positions() reads the overflow lane by walking these children — so a
	# stale token would answer for an enemy that has already walked onto the grid,
	# the advance would measure as "didn't move", and the slide would never play.
	for c in _offgrid_box.get_children():
		if c == _offgrid_label:
			continue
		_offgrid_box.remove_child(c)
		c.queue_free()

	# Enemies standing on the board, drawn BACK-TO-FRONT: a body lower on the grid
	# is nearer the viewer, so it paints over the ones above it where their
	# bounding boxes overlap. Sorting by the bottom edge of the footprint (then the
	# top edge, then the column) makes a tall enemy hang in front of what it
	# reaches down past.
	# The enemy of the game being played right now stands on the board with
	# everything else (§7.2) — drawn with a thicker ring and a washed fill rather
	# than parked in a lane of its own, so "the thing I am playing for" is a body on
	# the field taking its turns like the rest.
	# The ground goes down before the bodies do, in both directions: the units and
	# the cell hovers into the layer under them, the tile strips into the layer
	# over them (see _rebuild_ground).
	_rebuild_ground()
	_refresh_tile_view()

	var placed: Array = []
	for entry in GameLoop2.stack:
		# INVISIBLE (§7.6) — the board does not draw it, does not badge it and does
		# not answer the mouse for it. It is standing there all the same: it blocks
		# the lane, it walks, and a bomb or a thrown bottle aimed at that SQUARE
		# still finds it (the ground layer takes those clicks, not the body). The
		# only thing it costs the player is knowing where it is.
		if GameLoop2.entry_hidden(entry):
			continue
		if int(entry.get("col", GameLoop2.offgrid_col())) <= GameLoop2.grid_cols():
			placed.append(entry)
	placed.sort_custom(func(a, b): return _draw_order_key(a) < _draw_order_key(b))
	for entry in placed:
		_add_enemy_node(entry)

	# Off-field: the overflow queue — bodies with nowhere on the board to stand,
	# which the current game's enemy can be one of when the back of the board is
	# already full.
	#
	# NO TALLER THAN THE BOARD. The lane is a column of 44px tokens, and every
	# spawn that finds the back column full queues here now (GameLoop2.spawn_to_stack)
	# — a crowded board could stack eight of them and run the page past a 720p
	# window. So it holds one token per ROW, a board cell being at least a token's
	# height, and the rest are counted on the last one ("+3"). Those are the ones
	# furthest back in the queue, so the bodies it draws are the next to walk on.
	# One token per LANE, level with it: the first body waiting by that lane (the
	# next to walk into it), with the rest counted on it ("+2"), so the column is
	# never taller than the board however long the queue gets.
	var by_lane: Dictionary = {}
	for entry in GameLoop2.stack:
		if GameLoop2.entry_hidden(entry):
			continue
		if int(entry.get("col", GameLoop2.offgrid_col())) > GameLoop2.grid_cols():
			var lane: int = clampi(int(entry.get("row", 0)), 0, maxi(0, GameLoop2.grid_rows() - 1))
			if not by_lane.has(lane):
				by_lane[lane] = []
			(by_lane[lane] as Array).append(entry)
	for lane in by_lane:
		var waiting: Array = by_lane[lane]
		var head: Dictionary = waiting[0]
		var tok: Control = _offgrid_token(head)
		var e: GoalEnemyData = head.get("enemy")
		var span: float = float(_span_size(e.footprint_rows() if e != null else 1, 1).y)
		tok.position = Vector2(0, _cell_pos(int(lane), 1).y + (span - OFFGRID_TOKEN) * 0.5)
		tok.size = Vector2(OFFGRID_TOKEN, OFFGRID_TOKEN)
		_offgrid_box.add_child(tok)
		if waiting.size() > 1:
			# On the token's holder, not the token: a PanelContainer would stretch it.
			var more: Control = _offgrid_more(waiting.slice(1))
			var host: Control = tok.get_meta("holder") if tok.has_meta("holder") else null
			if host != null:
				more.position = Vector2(OFFGRID_TOKEN - 26, -6)
				more.size = Vector2(26, 18)
				host.add_child(more)
	if _offgrid_label != null:
		_offgrid_label.visible = not by_lane.is_empty()
		_offgrid_label.position.y = _offgrid_label_y()
		# Over the tokens, which were all added after it.
		_offgrid_box.move_child(_offgrid_label, -1)

	_draw_last_strike()

	# Drop a selection that died / was bombed, then relabel the combat verbs.
	if push_target > 0 and _stack_entry(push_target).is_empty():
		push_target = 0
	refresh_toolbar()
	# After the toolbar, which is what can disarm the verb (no charges left).
	_refresh_push_arrows()
	_refresh_aim_cells()
	_repainting = false
	# A rebuild while a body is lit keeps it lifted.
	for inst in _highlighted:
		_lift(int(inst), true)
	repainted.emit()

# --- the ground: tile effects and units (§17) ------------------------------

# How much of a cell's height the tile-effect art takes, measured from the BOTTOM
# edge up: exactly half, so the top of the art lands on the middle of the cell. The
# body standing there keeps its whole top half — its head and whatever the art
# uses to be recognisable — and the ground reads across its feet.
const TILE_STRIP_FRACTION: float = 0.5
# The unit's art, as a fraction of the cell. Smaller than a body on purpose: a
# Landmine is something lying ON the floor, and one drawn at full cell size reads
# as another enemy.
const UNIT_ART_FRACTION: float = 0.62

# Paint everything on the board that is not a body: units into `_ground_layer`
# (under the enemies), tile-effect strips into `_tile_layer` (over them), and one
# hover region per furnished cell into the ground layer so the player can read
# what is on a square they can see.
#
# The hover lives in the LOWER layer deliberately. Tree order is input order, so
# an enemy control mounted afterwards takes the click first: a cell with a body on
# it answers with the body's own card, and only bare ground answers with the
# ground. That is the right precedence and it costs no branching to get.
func _rebuild_ground() -> void:
	if _ground_layer == null or _tile_layer == null:
		return
	var furnished: Dictionary = {}
	for cell in GameLoop2.units.keys():
		furnished[cell] = true
	for cell in GameLoop2.tiles.keys():
		furnished[cell] = true
		var tile: TileEffectData = GameLoop2.tile_at(cell)
		if tile == null:
			continue
		# A FLOOR tile (Ice) is the whole square, UNDER the body and under a frozen
		# block — laid first, so the units below go on top of it. A body standing
		# on it draws its own copy between its panel and its picture
		# (_add_enemy_node), since the panel would hide this one.
		if tile.is_floor():
			_ground_layer.add_child(_floor_tile(tile, cell))
		else:
			_tile_layer.add_child(_tile_strip(cell, tile))
	# THE TILE ON TOP (Glass over fire or ice, GameLoop2.tiles_top): after the
	# ground's strips, so it is drawn over them as it lies over them.
	for cell in GameLoop2.tiles_top.keys():
		furnished[cell] = true
		var top: TileEffectData = GameLoop2.top_tile_at(cell)
		if top != null:
			_tile_layer.add_child(_tile_strip(cell, top))
	var frozen_drawn: Dictionary = {}
	for cell in GameLoop2.units.keys():
		var unit: UnitData = GameLoop2.unit_at(cell)
		if unit == null:
			continue
		# A FROZEN BODY is drawn ONCE, over its whole footprint, as the enemy it was.
		if GameLoop2.is_frozen_at(cell):
			var group: int = GameLoop2.frozen_group_at(cell)
			if not frozen_drawn.has(group):
				frozen_drawn[group] = true
				var node: Control = _frozen_node(group, unit)
				_ground_layer.add_child(node)
				if node.has_meta("push_button"):
					var push: Button = node.get_meta("push_button")
					push.position += node.position
					_badge_layer.add_child(push)
			continue
		_ground_layer.add_child(_unit_node(cell, unit))
	for cell in furnished.keys():
		_ground_layer.add_child(_ground_hover(cell))
	# The drops LAST, so they take the press on a square that also has ground under
	# them: tree order is input order here (see the header above), and loot is the
	# one thing on bare floor that answers a click rather than a hover. Bodies are
	# mounted in the layer above and would still win — which never comes up, because
	# a body moving onto a piece shoves it aside (GameLoop2._move_entry).
	for cell in GameLoop2.drop_cells():
		_ground_layer.add_child(_drop_node(cell))

# A FLOOR tile (TileEffectData.is_floor — Ice) on `cell`, in coordinates relative to
# `origin` (where its parent stands on the board): the whole square, JOINED to every
# neighbouring square of the same floor (the owner, 30 Nov 2026: "make sure the ice
# is together"). See _ice_patch.
func _floor_tile(tile: TileEffectData, cell: Vector2i, origin: Vector2 = Vector2.ZERO) -> Control:
	var patch: Control = _ice_patch(tile.image, cell,
		func(c: Vector2i) -> bool:
			var t: TileEffectData = GameLoop2.tile_at(c)
			return t != null and t.id == tile.id,
		origin, 1.0)
	patch.name = "Floor"
	patch.set_meta("floor_tile", tile.id)
	return patch

# ONE SQUARE OF A JOINED-UP SURFACE OF ICE — the floor (Ice) or a frozen body's ice.
# The square on `cell`, reaching over the gap to its right and below it when
# `joined` says the square there is the same ice (and so over the corner between
# four), so neighbouring squares run into one another rather than standing apart
# on the board's gaps. Filled with `tex` TILED FROM THE BOARD'S ORIGIN at the whole
# multiple of its size nearest a square (Crypt of the NecroDancer's 24 px ice at 4x
# on a 94 px square): every patch reads its part of one pattern, so the stripes
# carry on from square to square, and every art pixel is the same size on screen.
# In coordinates relative to `origin`, the board position of the patch's parent.
func _ice_patch(tex: Texture2D, cell: Vector2i, joined: Callable, origin: Vector2,
		alpha: float) -> Control:
	var at: Vector2 = _cell_pos(cell.y, cell.x)
	var size := Vector2(_cell, _cell)
	if joined.call(cell + Vector2i(1, 0)):
		size.x += CELL_SEP
	if joined.call(cell + Vector2i(0, 1)):
		size.y += CELL_SEP
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.position = at - origin
	holder.size = size
	holder.clip_contents = true
	holder.modulate = Color(1, 1, 1, alpha)
	if tex != null:
		var side: float = float(tex.get_width())
		var k: int = maxi(1, int(round(float(_cell) / side)))
		var art := TextureRect.new()
		art.texture = tex
		art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE    # before the size
		art.stretch_mode = TextureRect.STRETCH_TILE
		art.scale = Vector2(k, k)
		# Anchored at the board's origin: this patch shows its own part of it.
		art.position = -at
		art.size = (at + size) / float(k) + Vector2(side, side)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(art)
	return holder

# The tile's art, sitting on the bottom half of its cell. THE ART AND NOTHING
# ELSE — no panel behind it and no outline around it, so whatever the art doesn't
# cover stays see-through and the body underneath reads through the gaps. A wash
# would have made every furnished cell a solid block; a border would have drawn a
# box the effect does not actually have edges at.
#
# `KEEP_ASPECT` rather than `KEEP_ASPECT_COVERED`, so the WHOLE image is shown —
# covered fills the box by cropping whatever overflows, which quietly ate the top
# and bottom of a square flame in a half-height box.
#
# FITTED, CENTRED ACROSS AND STANDING ON THE FLOOR (Glass, the owner, 6 Dec 2026:
# "not centred in the middle of the square, it should be touching the bottom").
# The art's box is its own fitted size, put at the bottom of the strip, so art
# wider than the strip — which fits by width and comes out shorter than it — sits
# on the cell's bottom edge instead of floating in the middle of the strip. Art
# that fits by height (Fire, Web, Glass) fills the strip either way.
func _tile_strip(cell: Vector2i, tile: TileEffectData) -> Control:
	var height: int = maxi(10, int(round(_cell * TILE_STRIP_FRACTION)))
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.position = _cell_pos(cell.y, cell.x) + Vector2(0, _cell - height)
	holder.size = Vector2(_cell, height)
	if tile.image != null:
		var box: Rect2 = strip_art_rect(tile.image.get_size(), _cell, height)
		var art := UITheme.crisp_tex(tile.image, height)
		art.custom_minimum_size = box.size
		art.size = box.size
		art.position = box.position
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(art)
	return holder

# --- the tile view -------------------------------------------------------------
#
# THE GROUND, SEEN CLEARLY (the owner, 16 Dec 2026). A tile is drawn as a strip
# across the bottom half of its square so the body on it stays readable, which
# makes the ground itself hard to read on a crowded board. The tile view turns
# that round for as long as it is asked for: the bodies, their badges and the
# strips fade to TILE_VIEW_FADE, and every tile is drawn over its WHOLE square on
# a dark plate, with its name along the bottom — a tile on top (Glass) over the
# ground it lies on. Asked for two ways, either of which holds it up: the mouse on
# the chip above the grid, or Ctrl held down anywhere.
const TILE_VIEW_FADE: float = 0.15
const TILE_VIEW_PLATE := Color(UITheme.BG_DEEP, 0.85)
var _tile_view_layer: Control
var _tile_view_chip: Button
var _tile_view_hover: bool = false
var _tile_view_ctrl: bool = false

func _build_tile_view_chip() -> Control:
	_tile_view_chip = Button.new()
	_tile_view_chip.name = "TileViewChip"
	_tile_view_chip.text = "Tiles · Ctrl"
	_tile_view_chip.focus_mode = Control.FOCUS_NONE
	_tile_view_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tile_view_chip.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	_tile_view_chip.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	# Hidden while the board has no tiles: there is nothing for it to show.
	_tile_view_chip.visible = false
	_tile_view_chip.mouse_entered.connect(func():
		_tile_view_hover = true
		_update_tile_view())
	_tile_view_chip.mouse_exited.connect(func():
		_tile_view_hover = false
		_update_tile_view())
	return _tile_view_chip

# Ctrl, held anywhere, holds the view up; let go and it is gone. Read and never
# consumed, so a Ctrl+key shortcut elsewhere still gets the key.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo:
		return
	if key.keycode != KEY_CTRL and key.physical_keycode != KEY_CTRL:
		return
	if _tile_view_ctrl != key.pressed:
		_tile_view_ctrl = key.pressed
		_update_tile_view()

# A Ctrl let go in another window never arrives here, so leaving the window
# drops the view rather than leaving it stuck up.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _tile_view_ctrl:
		_tile_view_ctrl = false
		_update_tile_view()

func is_tile_view() -> bool:
	return _tile_view_layer != null and _tile_view_layer.visible

# For a caller (and a test) that wants the view up or down directly; the same as
# the mouse on the chip.
func set_tile_view(on: bool) -> void:
	_tile_view_hover = on
	_update_tile_view()

func _board_has_tiles() -> bool:
	return not GameLoop2.tiles.is_empty() or not GameLoop2.tiles_top.is_empty()

func _update_tile_view() -> void:
	if _tile_view_layer == null:
		return
	var on: bool = _tile_view_hover or _tile_view_ctrl
	if on != _tile_view_layer.visible:
		_tile_view_layer.visible = on
		var a: float = TILE_VIEW_FADE if on else 1.0
		for layer in [_ground_layer, _enemy_layer, _badge_layer, _lift_layer, _tile_layer]:
			if layer != null:
				layer.modulate.a = a
	if on:
		_fill_tile_view()

# Called on every paint: the chip follows whether there is ground to show, and an
# open view is redrawn against the board as it now stands.
func _refresh_tile_view() -> void:
	if _tile_view_chip != null:
		var any: bool = _board_has_tiles()
		if not any and _tile_view_hover:
			# A chip hidden under the mouse sends no mouse_exited.
			_tile_view_hover = false
		_tile_view_chip.visible = any
	_update_tile_view()

func _fill_tile_view() -> void:
	for c in _tile_view_layer.get_children():
		_tile_view_layer.remove_child(c)
		c.queue_free()
	var cells: Dictionary = {}
	for cell in GameLoop2.tiles.keys():
		cells[cell] = true
	for cell in GameLoop2.tiles_top.keys():
		cells[cell] = true
	for cell in cells.keys():
		var shown: Array = []
		var ground: TileEffectData = GameLoop2.tile_at(cell)
		if ground != null:
			shown.append(ground)
		var top: TileEffectData = GameLoop2.top_tile_at(cell)
		if top != null:
			shown.append(top)
		if not shown.is_empty():
			_tile_view_layer.add_child(_tile_view_cell(cell, shown))

# One square of the view: the plate, each tile's art over the whole square (the
# ground first, what lies on it over that), and their names along the bottom.
func _tile_view_cell(cell: Vector2i, shown: Array) -> Control:
	var holder := Panel.new()
	holder.name = "TileViewCell"
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.position = _cell_pos(cell.y, cell.x)
	holder.size = Vector2(_cell, _cell)
	holder.add_theme_stylebox_override("panel",
		UITheme.flat(TILE_VIEW_PLATE, 4, 0, 1, UITheme.BORDER))
	holder.set_meta("cell", cell)
	var names: PackedStringArray = []
	for t in shown:
		var tile: TileEffectData = t
		names.append(tile.display_name)
		if tile.image == null:
			continue
		var art := UITheme.crisp_tex(tile.image, _cell)
		art.size = Vector2(_cell, _cell)
		holder.add_child(art)
	var label := Label.new()
	label.text = " / ".join(names)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", UITheme.FONT_TINY)
	label.add_theme_color_override("font_color", UITheme.TEXT)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", 4)
	label.size = Vector2(_cell, _cell - 2)
	holder.add_child(label)
	return holder

# Where a picture of `tex_size` is drawn in a strip `width` x `height`: as big as
# fits without cropping, centred across, its bottom edge on the strip's.
static func strip_art_rect(tex_size: Vector2, width: int, height: int) -> Rect2:
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return Rect2(0, 0, width, height)
	var k: float = minf(float(width) / tex_size.x, float(height) / tex_size.y)
	var fit := Vector2(round(tex_size.x * k), round(tex_size.y * k))
	return Rect2(Vector2(round((width - fit.x) / 2.0), height - fit.y), fit)

# THE ICE, drawn in the shape of the footprint (scripts/redesign2/FrozenIce.gd —
# the stand-in look of FrozenBody.png, until the owner has the ice drawn): behind
# the enemy, and again IN FRONT of it at FROZEN_ICE_ALPHA, so the frost and the
# rim lie over the sprite's edges.
const FROZEN_ICE := preload("res://scripts/redesign2/FrozenIce.gd")
const FROZEN_TINT := Color(0.78, 0.9, 1.0)
# The ice's Push button, in the blue of the ice's own fill (FrozenIce.FILL).
const FROZEN_PUSH_TINT := Color(0.45, 0.76, 1.0)
# The ice a frozen body is drawn in: the Ice tile's floor, behind the enemy and,
# at this much, over it.
const FROZEN_ICE_TILE := &"ice"
const FROZEN_ICE_OVER: float = 0.45
# The pill's icon: THE PUSH ICON (the owner, 16 Dec 2026: "this should be the new
# default push icon"), the same ➠ as the verb under the portrait. It was ➜.
const FROZEN_PUSH_GLYPH := PUSH_GLYPH
const FROZEN_ICE_ALPHA: float = 0.55
# The enemy is fitted, centred, into the glass inside the rim, grown by this much
# of a cell under it (the owner: "it's fine if the black line covers a little").
const FROZEN_OVERLAP: float = 0.03

# The glass inside the rim of a frozen block `span` across, its cells `cell`
# wide — what the enemy is centred in.
static func frozen_face(span: Vector2, cell: float) -> Rect2:
	return Rect2(Vector2.ZERO, span).grow(-(FROZEN_ICE.MARGIN + FROZEN_ICE.RIM) * cell)

# One layer of the ice over frozen `cells` (board cells), its box starting at `lo`.
func _frozen_ice(cells: Array, lo: Vector2i, span: Vector2, alpha: float) -> Control:
	var ice: Control = FROZEN_ICE.new()
	ice.name = "FrozenIce"
	ice.cells = cells.map(func(c: Vector2i) -> Vector2i: return c - lo)
	ice.cell = float(_cell)
	ice.gap = float(CELL_SEP)
	ice.size = span
	ice.modulate = Color(1, 1, 1, alpha)
	ice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return ice

# A FROZEN BODY (Freeze): ice in the shape of the cells it covers — a 2x2 frozen
# solid is still a 2x2, an L an L — with the WHOLE enemy centred inside it,
# cooled blue, behind a see-through copy of the ice.
func _frozen_node(group: int, unit: UnitData) -> Control:
	var cells: Array = GameLoop2.frozen_cells(group)
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := Vector2i(-1, -1)
	for c: Vector2i in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	var span: Vector2 = _span_size(hi.y - lo.y + 1, hi.x - lo.x + 1)
	var holder := Control.new()
	holder.name = "Frozen%d" % group
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.position = _cell_pos(lo.y, lo.x)
	holder.size = span
	holder.set_meta("frozen_group", group)
	var e: GoalEnemyData = GameLoop2.frozen_enemy_at(cells[0]) if not cells.is_empty() else null
	var portrait: Texture2D = e.image if e != null else null
	# THE ICE, in the footprint's own shape: a 1x2 is a long block, a 2x1 a tall
	# one, and an L an L (the owner, 29 Nov 2026).
	var cube_rect := Rect2(Vector2.ZERO, span)
	holder.add_child(_frozen_ice(cells, lo, span, 1.0))
	# …and THE WHOLE ENEMY INSIDE IT (the owner: "make sure the entire enemy
	# sprite is inside it"), centred in the glass.
	var face: Rect2 = frozen_face(span, _cell)
	# The picture goes inside a MASK in the ice's own shape, so no part of it sits
	# outside the ice — an L-shaped enemy's sprite fills its whole box, and the
	# notch is not ice (the owner, 29 Nov 2026).
	var mask: Control = _frozen_ice(cells, lo, span, 1.0)
	mask.name = "FrozenMask"
	mask.solid = true
	mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	holder.add_child(mask)
	if portrait != null:
		# Grown a little PAST the face (the owner, 29 Nov 2026: "it's fine if the
		# black line covers a little bit"), so the picture is as big as the face
		# allows and its edges tuck under the outline drawn in front of it.
		var inner := face.grow(FROZEN_OVERLAP * _cell)
		var art := TextureRect.new()
		art.name = "FrozenEnemy"
		art.texture = portrait
		# IGNORE_SIZE FIRST: until it is set, the texture's own size is the
		# minimum, and a size assigned before it snaps back up to the picture's.
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.position = inner.position
		art.size = inner.size
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.modulate = FROZEN_TINT
		if UITheme.is_pixel_art(portrait, inner.size) or UITheme.is_small_art(portrait):
			art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		else:
			art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mask.add_child(art)
	# THE ICE IT IS FROZEN IN (the owner, 30 Nov 2026): the Ice tile's own floor,
	# one tile per square and lined up with it, behind the enemy and again over it
	# at FROZEN_ICE_OVER — Crypt of the NecroDancer's floor ice, so a frozen body
	# and an ice tile are plainly the same ice.
	var ice_tile: TileEffectData = Data.get_tile(FROZEN_ICE_TILE)
	if ice_tile != null and ice_tile.image != null:
		var own: Dictionary = {}
		for c in cells:
			own[c] = true
		var in_block := func(c: Vector2i) -> bool: return own.has(c)
		var origin: Vector2 = _cell_pos(lo.y, lo.x)
		var behind_at: int = 0
		for c: Vector2i in cells:
			var back: Control = _ice_patch(ice_tile.image, c, in_block, origin, 1.0)
			back.name = "FrozenFloor"
			mask.add_child(back)
			mask.move_child(back, behind_at)
			behind_at += 1
			var over: Control = _ice_patch(ice_tile.image, c, in_block, origin, FROZEN_ICE_OVER)
			over.name = "FrozenFloor"
			mask.add_child(over)
	# The ice again, IN FRONT of the enemy and see-through: the frost, the shine
	# and the outline lie over it, which is what makes it read as inside the ice.
	holder.add_child(_frozen_ice(cells, lo, span, FROZEN_ICE_ALPHA))
	# ITS HEALTH, as a poop wears it — always, though it is only ever 1: it is the
	# number that says one enemy hit breaks it.
	if not cells.is_empty():
		var hp: int = int((GameLoop2.units.get(cells[0], {}) as Dictionary).get("health", 1))
		var hp_badge: Label = _unit_health_badge(hp, span.y)
		# TOP-LEFT on the ice, not the poop's bottom-left: the bottom of the ice is
		# where its Push button goes, and on a one-cell-wide block the two would
		# overlap. Same badge, same look.
		hp_badge.position = Vector2(cube_rect.position.x + UITheme.GAP_HAIR, UITheme.GAP_HAIR)
		holder.add_child(hp_badge)
	# ITS PUSH, AS A BUTTON along the bottom of the ice (the owner, 29 Nov 2026):
	# "➜ Push 3", an arrow and the one push it has, while that
	# push is left. Pressing it brings up the arrows (toggle_frozen_target), as a
	# click on the ice does. It rides on the holder's meta and is mounted in the
	# BADGE layer by _rebuild_ground, above the ground's hover boxes that would
	# otherwise take its press.
	if not cells.is_empty() and GameLoop2.frozen_pushes_left(cells[0]) > 0:
		holder.set_meta("push_button", _frozen_push_button(group,
			GameLoop2.frozen_pushes_left(cells[0]), _frozen_bottom(cells, lo, span)))
	return holder

# The bottom row of a frozen block's cells, in the holder's coordinates: what its
# Push button is centred along, so on an L whose bottom row is short the button
# sits on ice rather than on the bare floor of the notch.
func _frozen_bottom(cells: Array, lo: Vector2i, span: Vector2) -> Rect2:
	var bottom: int = -1
	for c: Vector2i in cells:
		bottom = maxi(bottom, c.y)
	var left: int = 1 << 20
	var right: int = -1
	for c: Vector2i in cells:
		if c.y == bottom:
			left = mini(left, c.x)
			right = maxi(right, c.x)
	var x0: float = (left - lo.x) * _cell_step
	var x1: float = (right - lo.x) * _cell_step + _cell
	return Rect2(x0, span.y - _cell, x1 - x0, _cell)

# The Push button on a frozen body: centred along the bottom row of the ice
# (`ice`), inside its rim, in the holder's coordinates (the caller moves it to
# the board's).
func _frozen_push_button(group: int, pushes: int, ice: Rect2) -> Button:
	# A PILL, the size of a pack cell's Use button (LootGrid._tighten): the micro
	# size in the tight face — the font for a small button laid over a picture —
	# no padding above or below, 3 px either side, and the pack's button height.
	# Ice blue (the owner: "blue to match the cube"), on the Push verb's plates.
	var b: Button = _hero_verb_button(FROZEN_PUSH_TINT)
	b.name = "FrozenPush"
	b.tooltip_text = "Push this frozen body for free; it slides until something stops it. Once only."
	for state in ["normal", "hover", "pressed", "focus"]:
		var box: StyleBox = b.get_theme_stylebox(state).duplicate()
		box.content_margin_top = 0
		box.content_margin_bottom = 0
		box.content_margin_left = 3
		box.content_margin_right = 3
		if box is StyleBoxFlat:
			(box as StyleBoxFlat).set_corner_radius_all(4)
		b.add_theme_stylebox_override(state, box)
	# The tight face carries no symbols, so the arrow is a label of its own in the
	# glyph chain beside the words, and the button's own text stays empty (which
	# also keeps the rogue rule's Px437 off it).
	b.add_theme_font_override("font", UITheme.tight_font())
	b.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
	# Each an InkText, centred on what it draws rather than on its font's line
	# box (see PUSH_GLYPH), in a row centred on the pill both ways.
	var row := HBoxContainer.new()
	row.name = "Face"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	var glyph: Control = InkText.new()
	glyph.name = "Glyph"
	glyph.text = FROZEN_PUSH_GLYPH
	glyph.add_theme_font_override("font", UITheme.glyph_font())
	# A step bigger than the words, which is where the arrow reads cleanly. It may
	# stand a hair proud of the pill; it is centred on it.
	glyph.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	var word: Control = InkText.new()
	word.name = "Word"
	# Just "Push": it slides as far as it can (the owner, 20 Dec 2026), so there is
	# no distance to show. The button is there only while its one push is left.
	word.text = "Push"
	word.add_theme_font_override("font", UITheme.tight_font())
	word.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
	for l: Control in [glyph, word]:
		l.add_theme_color_override("font_color", FROZEN_PUSH_TINT.lerp(Color.WHITE, 0.55))
		l.size_flags_vertical = Control.SIZE_FILL
		row.add_child(l)
	b.add_child(row)
	b.set_meta("frozen_group", group)
	# Its fonts are overridden on the parts, so the ink is known before the pill
	# is in the tree: 3 px either side of it, at the pack's button height.
	var inner: Vector2 = row.get_combined_minimum_size()
	var at := Vector2(inner.x + 2 * (3 + UITheme.GAP_HAIR), LootSlot.USE_H)
	b.custom_minimum_size = at
	b.size = at
	# ON THE BOTTOM LINE (the owner, 30 Nov 2026): centred on the ice's rim along
	# the bottom of its bottom row, straddling it.
	var rim_y: float = ice.end.y - (FROZEN_ICE.MARGIN + FROZEN_ICE.RIM * 0.5) * _cell
	b.position = Vector2(ice.get_center().x - at.x * 0.5, rim_y - at.y * 0.5)
	b.pressed.connect(func(): toggle_frozen_target(group))
	return b

# A unit lying on the floor: its art, centred in the cell and drawn small.
func _unit_node(cell: Vector2i, unit: UnitData) -> Control:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.position = _cell_pos(cell.y, cell.x)
	holder.size = Vector2(_cell, _cell)
	if unit.image != null:
		var side: int = maxi(16, int(round(_cell * UNIT_ART_FRACTION)))
		var art := UITheme.crisp_tex(unit.image, side)
		art.position = Vector2((_cell - side) * 0.5, (_cell - side) * 0.5)
		art.size = Vector2(side, side)
		holder.add_child(art)
	# A unit that takes more than one blow wears its Health, the way a body does —
	# a poop is a wall the stack chews through, and how far through is the read.
	var hp: int = int((GameLoop2.units.get(cell, {}) as Dictionary).get("health", unit.health))
	if unit.health > 1:
		holder.add_child(_unit_health_badge(hp, _cell))
	return holder

# A unit's Health, in the bottom-left corner of a box `height` tall: the badge a
# poop wears, and a frozen body wears the same one (the owner, 29 Nov 2026).
func _unit_health_badge(hp: int, height: float) -> Label:
	var badge := Label.new()
	badge.name = "UnitHealth"
	badge.text = "♥%d" % hp
	badge.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	badge.add_theme_color_override("font_color", UITheme.TEXT)
	badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	badge.add_theme_constant_override("outline_size", 4)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.position = Vector2(UITheme.GAP_HAIR, height - UITheme.FONT_SMALL - UITheme.GAP_SNUG)
	Cosmetics.apply_glyph(badge)
	return badge

# --- loot on the floor (§8.2) -----------------------------------------------

# The glyph the floor is drawn with when its art will not load, and the gold a
# drop is ringed in. The ring stayed gold when the contents became loot: it is the
# board saying "this is a thing you can pick up", and it is the same colour on the
# haul screen's heading.
const CHEST_GLYPH := "✦"
const CHEST_GOLD := Color(1.0, 0.83, 0.36)
# How much of the cell the token takes. Smaller than a body for the reason a unit
# is: this is something LYING on the square, not standing on it.
const CHEST_ART_FRACTION: float = 0.58

# Loot lying on `cell`: a pressable token in the middle of the square. Pressing it
# YOU PICK IT UP BY PICKING IT UP (§8.2). The token is a drag HANDLE (`FloorLoot`)
# and nothing else: drag it and the pack appears beside the board for as long as
# the piece is in the air (`DragPackPanel`, mounted by the page off
# NOTIFICATION_DRAG_BEGIN), drop it in a slot or the bin, and both the carry and
# the panel end together. There is no click, deliberately — clicking used to open
# a whole modal whose only job was to put the pack on screen so that this same drag
# could happen inside it.
#
# IT WEARS ITS OWN ART (§8.2). What fell used to be a relic chest, and a chest is
# a question the board is not allowed to answer, so the square could only show a
# gold glyph. A scroll, a pill or a potion IS a thing: it is drawn as the picture
# the pack and the loot window draw it as, so a piece is recognised across the
# board — and an unidentified one still shows only the anonymous vial or capsule
# it shows everywhere else, which is the whole of what the player is allowed to
# know.
#
# EXCEPT A CARD, WHICH IS FACE DOWN HERE (docs/cards-design.md §3). It is the one
# kind whose floor picture is not its pack picture: on the square it wears its
# DECK'S icon, and it turns over when it is picked up. So `face_up` is false at
# this one call site and true at every other, which is the whole of the mechanism
# — see LootSystem.art_texture for why the side is a property of where the card is
# rather than a flag on the entry.
#
# THE HORSE DOSE COMES BACK BIGGER here too (LootSystem.art_box, §4.3): the token
# takes its size from the art rather than from a constant, so the one tell that
# distinguishes a horse pill survives being drawn on a battlefield. It still fits
# inside the square — 0.58 of a cell at 1.3x is under three quarters of one.
func _drop_node(cell: Vector2i) -> Control:
	var held: Dictionary = GameLoop2.drop_at(cell)
	var entry = held.get("loot")
	var loot: Dictionary = entry if entry is Dictionary else {}
	var base: int = maxi(20, int(round(_cell * CHEST_ART_FRACTION)))
	var side: int = maxi(base, LootSystem.art_box(loot, base)) if not loot.is_empty() else base
	# A boss's drop is ringed thicker, the same way its body is: what fell there is
	# worth crossing the board for.
	var ring: int = 3 if bool(held.get("boss", false)) else 2
	var token := FloorLoot.new()
	token.entry = loot
	token.cell = cell
	token.ring = ring
	token.tint = CHEST_GOLD
	token.position = _cell_pos(cell.y, cell.x) + Vector2((_cell - side) * 0.5, (_cell - side) * 0.5)
	token.size = Vector2(side, side)
	token.custom_minimum_size = Vector2(side, side)
	var art: Texture2D = LootSystem.art_texture(loot, false) if not loot.is_empty() else null
	if art != null:
		# Inset by the ring so the picture sits inside the frame rather than under
		# it, and mouse-transparent (crisp_tex already is) so the grab belongs to the
		# token underneath.
		var pad: int = ring + 1
		var tex: TextureRect = UITheme.crisp_tex(art, side - pad * 2)
		tex.position = Vector2(pad, pad)
		tex.size = Vector2(side - pad * 2, side - pad * 2)
		token.add_child(tex)
	else:
		# No art to draw — an empty square, or a kind whose picture is missing. The
		# glyph is what the floor wore before loot landed on it, and it still says
		# "something is here" rather than leaving a bare ring.
		var mark := Label.new()
		mark.text = CHEST_GLYPH
		mark.add_theme_color_override("font_color", CHEST_GOLD)
		mark.add_theme_font_size_override("font_size", maxi(12, int(side * 0.5)))
		mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		token.add_child(mark)
	HoverCard.attach(token, drop_hover(cell))
	return token

# What loot on the floor says when you point at it: the SAME card the pack, the
# loot window and the drop modal show for that piece (LootSystem.hover_card), plus
# the two things that are only true of a piece lying on a battlefield — where it
# is, and what happens to it if you leave it there.
#
# Which is the change of heart the floor's contents bought. A chest's card
# deliberately said nothing about what was inside, because reading the answer off
# a tooltip would have made opening it a formality; loot has no such secret to
# keep. An unidentified piece still keeps its own — it reads "Unidentified Pill"
# here exactly as it does in the pack.
#
# A CARD IS THE ONE THING ON THIS BOARD THAT IS STILL A CHEST, in that narrow
# sense: face down it names its deck and not itself, and reading it off this
# tooltip is exactly the formality picking it up exists to prevent.
func drop_hover(cell: Vector2i) -> Dictionary:
	var held: Dictionary = GameLoop2.drop_at(cell)
	if held.is_empty():
		return {}
	var entry = held.get("loot")
	if not (entry is Dictionary) or (entry as Dictionary).is_empty():
		return {}
	var card: Dictionary = LootSystem.hover_card(entry, false)
	card["subtitle"] = "%s  ·  on the floor, column %d, row %d" \
		% [String(card.get("subtitle", "")), cell.x, cell.y + 1]
	var lines: Array = (card.get("lines", []) as Array).duplicate()
	lines.append("Click to pick it up — or use it, or bin it.")
	lines.append("If it's still here when you report, it goes to the haul screen.")
	if bool(held.get("boss", false)):
		lines.append("A boss left this.")
	card["lines"] = lines
	return card

# The invisible hover region that reads a furnished cell. One per cell, carrying
# the same HoverCard an enemy, an item and a status get — the ground used to
# answer with Godot's grey system tooltip, which is the one thing on this board
# that looked like it belonged to another program.
#
# A HoverBox rather than a bare Control because the card only appears on a class
# that defines `_make_custom_tooltip` (see HoverCard's header), and a VBoxContainer
# with no children draws nothing, which is what an invisible hot spot has to do.
func _ground_hover(cell: Vector2i) -> Control:
	var hot := HoverBox.new()
	hot.mouse_filter = Control.MOUSE_FILTER_STOP
	hot.position = _cell_pos(cell.y, cell.x)
	hot.size = Vector2(_cell, _cell)
	HoverCard.attach(hot, ground_hover(cell))
	# A FROZEN BODY IT CAN PUSH (its free push, or a Push charge) answers a
	# click: its arrows come up.
	if GameLoop2.frozen_pushable(cell):
		var group: int = GameLoop2.frozen_group_at(cell)
		hot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		hot.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed \
					and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				toggle_frozen_target(group))
	return hot

# Show (or hide) the push arrows around frozen body `group`.
func toggle_frozen_target(group: int) -> void:
	frozen_target = 0 if frozen_target == group else group
	refresh()

# The hover model for whatever is on `cell`. Public, so a test can ask what a
# square would say without going near the mouse.
#
# ONE CARD for a square with both a unit and a tile effect on it: "what is on this
# square" is one question and two cards stacked on one cell would be two answers
# to it. The UNIT heads the card — it is the thing standing there, and the thing
# whose Health is about to matter — and the tile joins it as a pip and a line, the
# same way a status rides an enemy's card rather than opening one of its own.
#
# A TILE ON TOP (Glass over fire) joins the same way: the ground's card, or the
# unit's, then a line naming it and its own lines.
func ground_hover(cell: Vector2i) -> Dictionary:
	var unit: UnitData = GameLoop2.unit_at(cell)
	var card: Dictionary = {}
	if unit != null:
		var held = GameLoop2.units.get(cell, {})
		card = unit.hover_card(int(held.get("health", unit.health)))
		if GameLoop2.is_frozen_at(cell):
			card = frozen_hover(cell, card)
	for tile in GameLoop2.tiles_on(cell):
		var t: TileEffectData = tile
		var part: Dictionary = t.hover_card(GameLoop2.tile_games_left(cell, t.is_top()))
		if card.is_empty():
			card = part
			continue
		var says: String = ("Standing on %s." if unit != null else "%s on top.") % t.display_name
		# Its clock says whose it is: two bare "⏱ N games" on one card would not.
		var pips: Array = []
		for pip in part.get("pips", []):
			var named: Dictionary = (pip as Dictionary).duplicate()
			named["text"] = "%s %s" % [t.display_name, String(named.get("text", ""))]
			pips.append(named)
		card["pips"] = (card.get("pips", []) as Array) + pips
		card["lines"] = (card.get("lines", []) as Array) + [says] + (part.get("lines", []) as Array)
	return card

# A frozen body's card: the enemy it was, in ice, and what can still be done with
# it. Built on the unit's own card so its Health and art stay the unit's.
func frozen_hover(cell: Vector2i, card: Dictionary) -> Dictionary:
	var e: GoalEnemyData = GameLoop2.frozen_enemy_at(cell)
	card = card.duplicate(true)
	card["title"] = "Frozen %s" % (e.display_name if e != null else "body")
	var lines: Array = ["Beaten and frozen in place. It blocks the lane; one enemy hit breaks it."]
	if GameLoop2.frozen_pushes_left(cell) > 0:
		lines.append("Push it once for free; it slides until something stops it.")
	else:
		lines.append("Its one push is spent.")
	card["lines"] = lines
	return card

# What an armed verb's legal targets are ringed in. Deliberately the ACCENT the
# selection already uses rather than a new colour: "the verb is pointed at this"
# and "this is one of the things it could be pointed at" are the same idea one
# step apart, and a third hue on a board that already carries four threat colours
# is one more thing to learn.
const ARMED_TINT := Color(1.0, 0.72, 0.30)
# The outline a lit body wears over its picture (see `_add_enemy_node`).
const LIT_RING := Color(1.0, 1.0, 1.0, 0.95)

# Paint an enemy's footprint tiles for its current state. Hovering brightens the
# outline and lifts the fill (the "you can click this" cue); the selected enemy —
# the one the toolbar's Push / Bomb act on — keeps a thick accent ring. `frames`
# is one PanelContainer per cell the enemy fills, so an L reads as an L.
#
# The tiles sit UNDER the art and nowhere else. There was briefly a second set of
# outline-only tiles drawn ON TOP of it, so that a sprite filling its square edge
# to edge still showed a border — but a grid line ruled across every enemy's
# picture costs more than the border buys, and the threat colour, the selection
# ring and the hover cue all still read off the fill and the parts of the frame
# the art doesn't cover.
func _style_enemy_cell(frames: Array, accent: Color, selected: bool,
		hovered: bool, aimable: bool = false, pushing: bool = false) -> void:
	var border: Color = accent
	var width: int = 2
	var fill: Color = UITheme.PANEL
	# PUSHED INTO YOU WHEN THIS GAME ENDS (GameLoop2.push_targets): the board has
	# no room for the end-of-game bodies, so a newcomer shoves this one's lane
	# forward and it hits. A red outline, under any aim or selection drawn below.
	if pushing:
		border = UITheme.DANGER
		width = 3
	# ARMED. A verb is waiting to be pointed at something, and this body is one of
	# the things it could be pointed at — so the board says so, instead of a line of
	# toolbar text saying "click an enemy". The bodies that are NOT targets (the
	# enemy of the game being played) are left exactly as they were, so the lit set
	# reads as a set rather than as a colour change across the whole field.
	if aimable:
		border = ARMED_TINT
		width = 3
		fill = fill.lerp(ARMED_TINT, 0.28)
	# There used to be a washed fill here for "the enemy of the game being played",
	# so that body was tellable from its neighbours. It isn't one any more — every
	# body on this board is a follower on the same terms (GameLoop2.arrivals) — and
	# a treatment that says one of them is different would be a lie about the rules.
	if selected:
		border = UITheme.ACCENT
		width = 4
		fill = UITheme.PANEL.lerp(UITheme.ACCENT, 0.14)
	if hovered:
		border = border.lerp(Color.WHITE, 0.55)
		width = maxi(width, 3)
		fill = fill.lerp(Color.WHITE, 0.09)
	var box: StyleBox = UITheme.flat(fill, 6, 2, width, border)
	for f in frames:
		if not is_instance_valid(f):
			continue
		if f is FootprintFrame:
			f.fill = fill
			f.border = border
			f.width = float(width)
			f.queue_redraw()
		else:
			f.add_theme_stylebox_override("panel", box)

# --- lighting a body up from outside the board -----------------------------

# Is this body currently lit — because the mouse is on it, or because something
# else asked for it (a checklist row being hovered)?
func _is_lit(instance: int) -> bool:
	return instance > 0 and (_hovered_instance == instance or _highlighted.has(instance))

# Light exactly `instances` (an Array of instance handles) and darken everything
# else. The board is one half of a pair — the goals on the checklist beside it are
# the other — and pointing at either half should light both, so the host calls
# this as the mouse crosses a row. Pass [] to clear.
#
# Repaints only the bodies whose state actually changed, so a mouse dragged down
# a checklist doesn't restyle the whole board on every row.
#
# AN INVISIBLE BODY (§7.6) IS NEVER LIT, and it takes no code here to keep that
# true: a hidden body registers no repaint callable because it is never drawn, so
# asking for it lights nothing. That is the rule the ability needs — its goal is
# on the checklist, and hovering that row must not point at the square it is
# standing on — and it holds by construction rather than by a check that could be
# forgotten on the next caller.
func highlight(instances: Array = []) -> void:
	var want: Dictionary = {}
	for inst in instances:
		if int(inst) > 0:
			want[int(inst)] = true
	if want == _highlighted:
		return
	var touched: Dictionary = {}
	for inst in _highlighted:
		touched[inst] = true
	for inst in want:
		touched[inst] = true
	_highlighted = want
	for inst in touched:
		var fn: Variant = _repaint_fns.get(inst)
		if fn is Callable and (fn as Callable).is_valid():
			(fn as Callable).call()
		_lift(int(inst), _is_lit(int(inst)))

# A LIT BODY IS LIFTED OVER ITS NEIGHBOURS, however it was lit (the owner, 17 Dec
# 2026). A body's ♥/⚔ row hangs below its own cells, over the top of the body
# underneath, and is part of its node: so a body lit from a checklist row, left
# where it stood in the layer, had the neighbour above's numbers drawn over its
# picture. The mouse's hover always lifted it (see `_add_enemy_node`); this is
# the same reorder for every other way of lighting one, and the same way back.
func _lift(inst: int, up: bool) -> void:
	if _repainting or _enemy_layer == null:
		return
	var node: Control = _enemy_nodes.get(inst)
	if node == null or not is_instance_valid(node) or node.get_parent() != _enemy_layer:
		return
	if up:
		_enemy_layer.move_child(node, -1)
	elif _hovered_instance != inst:
		var rest: int = int(node.get_meta("resting_index", node.get_index()))
		_enemy_layer.move_child(node, mini(rest, _enemy_layer.get_child_count() - 1))
	_set_lifted(inst, up or _hovered_instance == inst)

# …AND OVER ITS NEIGHBOURS' NUMBERS (the owner, 17 Dec 2026: "when you hover over
# an enemy the enemy above's health and attack are layered on top of the enemy
# you're highlighting" — "make sure that the image of the enemy you're
# highlighting is above the icons"). Every body's ♥/⚔ row and status corner live
# on the BADGE layer, over every body, so a reorder inside the enemy layer could
# never put a picture over them: the row of the body above, which hangs over the
# top edge of the one below, stayed on top. So a lifted body's DRAWN parts — its
# frame, its picture, and then its own badges — move up to `_lift_layer`, over
# every other body's badges, and back down when it is let go.
#
# Only what is drawn moves. The node itself stays in the enemy layer: it is the
# control under the mouse, and a control that changes parent under the cursor
# loses its hover (an exit, and then no exit when the mouse really leaves). Its
# children ignore the mouse, so a stand-in in the lift layer at the same rect
# draws them exactly where they were.
const LIFT_PROXY := &"lift_proxy"

func _set_lifted(inst: int, up: bool) -> void:
	if _lift_layer == null:
		return
	var node: Control = _enemy_nodes.get(inst)
	if node == null or not is_instance_valid(node):
		return
	var badges: Control = node.get_meta("badges") if node.has_meta("badges") else null
	if badges != null and not is_instance_valid(badges):
		badges = null
	var proxy: Control = node.get_meta(LIFT_PROXY) if node.has_meta(LIFT_PROXY) else null
	if proxy != null and not is_instance_valid(proxy):
		proxy = null
	if up:
		if proxy == null:
			proxy = Control.new()
			proxy.name = "Lifted"
			proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
			proxy.position = node.position
			proxy.size = node.size
			_lift_layer.add_child(proxy)
			for c in node.get_children():
				node.remove_child(c)
				proxy.add_child(c)
			node.set_meta(LIFT_PROXY, proxy)
			if badges != null and badges.get_parent() == _badge_layer:
				_badge_layer.remove_child(badges)
				_lift_layer.add_child(badges)
		else:
			# The latest lifted on top, its badges over its own picture.
			_lift_layer.move_child(proxy, -1)
			if badges != null and badges.get_parent() == _lift_layer:
				_lift_layer.move_child(badges, -1)
	elif proxy != null:
		for c in proxy.get_children():
			proxy.remove_child(c)
			node.add_child(c)
		node.remove_meta(LIFT_PROXY)
		_lift_layer.remove_child(proxy)
		proxy.queue_free()
		if badges != null and badges.get_parent() == _lift_layer:
			_lift_layer.remove_child(badges)
			_badge_layer.add_child(badges)

# Whether a body is drawn on the lift layer. Public for the tests.
func is_lifted(inst: int) -> bool:
	var node: Control = _enemy_nodes.get(inst)
	return node != null and is_instance_valid(node) and node.has_meta(LIFT_PROXY)

# Clicking an enemy. What that means depends on whether a verb is armed: with a
# Push armed it AIMS, with a Bomb armed it FIRES, and WITH NEITHER IT OPENS THE
# BODY'S CARD — always, for any body, at any moment. Reading the board is not a
# mode you can be knocked out of.
#
# The click used to SELECT as well, setting a target the verbs then aimed at from
# a distance (see `push_target`). It doesn't: a verb aims after it is armed, so a
# click with nothing armed has nothing to aim and is simply a look at a card.
func click_enemy(instance: int, entry: Dictionary, col: int) -> void:
	# EVERY body answers this the same way. There used to be an exemption for the
	# enemy of the game in play — it could not be selected, bombed or pushed,
	# because it was that game's own and shoving it would have answered the game
	# you had just committed to. Nothing belongs to a game now
	# (GameLoop2.arrivals), so nothing is exempt. What the click DOES is the armed
	# use's to say (`_aim`); with nothing armed it opens the body's card.
	match aim_use():
		# A PICK OF BODIES (Scare Monster): the click chooses, and a body that is
		# not a candidate is swallowed rather than opening its card over the lit
		# ones. Deferred: the choice redraws the board this body is drawn on.
		&"pick":
			if body_pick.candidate_for(instance) != null:
				body_pick.choose.call_deferred(instance)
			refresh()
			return
		# A PUSH holds the body it was clicked with, because only a push has a
		# second question to ask about it — and the click is the AIM, not a request
		# to read the card, which would bury the arrows it just put there.
		&"push":
			push_target = instance
			refresh()
			return
		# A BOMB goes off here: the click is the whole of its aiming, so it is also
		# what spends the charge. One press, one bomb.
		&"bomb":
			_take_aim()
			bomb_requested.emit(instance)
			return
		# An ITEM fires here for the same reason and on the same click.
		&"item":
			var armed: ItemData = _take_aim().get("item")
			item_aimed.emit(armed, instance)
			return
		# WHILE A PIECE OF LOOT IS ARMED the lit square over this body already took
		# the press, so the click is swallowed rather than read as a look at a card.
		&"loot":
			refresh()
			return
	enemy_inspected.emit(entry, col)
	refresh()

# --- aiming at the ground (§17) --------------------------------------------

# EVERY SQUARE AN ARMED VERB COULD BE POINTED AT, as one list. Two verbs aim at
# ground: a tile-aimed item inside the columns it authored (Red Candle), and the
# BOMB, which can be spent on any square of the board — an empty one included,
# because with Hot Bombs that is how fire gets laid in front of the stack and with
# Brimstone it is how a cross is aimed down a lane rather than off whoever happens
# to be standing in one.
#
# Empty when no ground-aiming verb is armed, which is what the picker draws
# against.
func target_cells() -> Array:
	match aim_use():
		&"bomb":
			return GameLoop2.target_cells("all")
		&"loot":
			return aim_cells(throw_request())
		&"item":
			return aim_cells(aiming_item)
	return []

# The cell picker a ground-aiming verb arms. Buttons over every legal square, in
# the topmost layer — the same place and for the same reason the push arrows live
# there: while a verb is armed, the things it can be pointed at should be the only
# things on the board that take a press.
#
# THE FILLS ARE TRANSLUCENT (alpha, not a lerp toward the background) and the
# buttons are NOT `flat`. Both matter: `flat` makes a Button skip its stylebox
# entirely, so the picker used to be eight invisible squares — legal, clickable,
# and completely unmarked — and an opaque wash would hide the body standing on the
# square the bomb is about to go off on.
#
# Nothing is drawn unless such a verb is armed, so the board is unchanged the rest
# of the time.
func _refresh_aim_cells() -> void:
	if _arrow_layer == null:
		return
	var cells: Array = target_cells()
	# THE NUMBERS STAND OVER THE LIT SQUARES, UNDER THE PUSH ARROWS. The arrow layer
	# is the last on the board, and the lit squares share it: each square's gold rim
	# was struck through the ♥ and ⚔ of the body above it, at the one moment the
	# player is choosing by them. The badges take no clicks, so standing them over
	# the picker costs it nothing.
	if _badge_layer != null and _badge_layer.get_parent() == _arrow_layer.get_parent():
		var field: Node = _arrow_layer.get_parent()
		if cells.is_empty():
			field.move_child(_arrow_layer, -1)
		else:
			field.move_child(_arrow_layer, _badge_layer.get_index()
				- (1 if _arrow_layer.get_index() < _badge_layer.get_index() else 0))
	for cell in cells:
		var btn := HoverButton.new()
		btn.position = _cell_pos(cell.y, cell.x)
		btn.size = Vector2(_cell, _cell)
		btn.custom_minimum_size = Vector2(_cell, _cell)
		btn.tooltip_text = _target_cell_hint(cell)
		btn.add_theme_stylebox_override("normal",
			UITheme.flat(Color(ARMED_TINT, 0.16), 6, 0, 2, ARMED_TINT))
		btn.add_theme_stylebox_override("hover",
			UITheme.flat(Color(ARMED_TINT, 0.38), 6, 0, 2, Color.WHITE))
		btn.add_theme_stylebox_override("pressed",
			UITheme.flat(Color(ARMED_TINT, 0.55), 6, 0, 2, Color.WHITE))
		btn.add_theme_stylebox_override("focus", UITheme.flat(Color(0, 0, 0, 0), 6, 0, 0))
		btn.pressed.connect(_click_cell.bind(cell))
		# A WEAPON SHOWS WHAT IT WOULD HIT from the square under the cursor: its Area
		# is a shape, and a shape is easier seen than read (§12).
		# A RAY SHOWS ITS WHOLE PATH, bounces and all, the way Ball x Pit draws
		# its aim line — for a weapon, and for EVERY wand (its Aim is on its card,
		# so the line gives nothing away): a ray wand draws its line, a square-aimed
		# one lights where it lands (WandSystem.preview_cells).
		if WeaponSystem.is_weapon(throwing_loot) or LootSystem.is_wand(throwing_loot) \
				or String(throwing_loot.get("type", "")) == "card":
			btn.mouse_entered.connect(_show_swing_preview.bind(cell))
			btn.mouse_exited.connect(_clear_swing_preview)
		_arrow_layer.add_child(btn)

# The squares a swing aimed at `cell` would hit, washed in the armed tint — drawn
# over the picker and under nothing, ignoring the mouse so the click still lands on
# the button beneath.
var _swing_preview: Array = []
# Bodies a press would push into the player, outlined in red — ONLY while the
# Completed Game or Lost a run button is hovered (show_push_preview).
var _pushing: Dictionary = {}

# Outline `instances` in red (empty clears it). Called by the page as the mouse
# enters and leaves the two buttons whose press can push a body into you.
func show_push_preview(instances: Array) -> void:
	var was: Dictionary = _pushing
	_pushing = {}
	for inst in instances:
		_pushing[int(inst)] = true
	for inst in was.keys() + _pushing.keys():
		var fn = _repaint_fns.get(int(inst))
		if fn is Callable and (fn as Callable).is_valid():
			(fn as Callable).call()

func push_preview() -> Array:
	return _pushing.keys()

func _show_swing_preview(cell: Vector2i) -> void:
	_clear_swing_preview()
	if _arrow_layer == null:
		return
	var lit: Array = []
	var path: Dictionary = {}
	if WeaponSystem.is_weapon(throwing_loot):
		var w: WeaponData = WeaponSystem.def(throwing_loot)
		if WeaponSystem.is_ray(throwing_loot):
			path = RayAim.trace(cell, w.bounce)
			lit = WeaponSystem.ray_hit_cells(w, path)
		else:
			lit = WeaponSystem.hit_cells(throwing_loot, cell)
	elif LootSystem.is_wand(throwing_loot):
		if WandSystem.previews_ray(throwing_loot):
			path = RayAim.trace(cell, WandSystem.data_for(throwing_loot).bounce)
		lit = WandSystem.preview_cells(throwing_loot, cell)
	elif String(throwing_loot.get("type", "")) == "card":
		lit = CardSystem.preview_cells(throwing_loot, cell)
	else:
		return
	for hit in lit:
		var r := Panel.new()
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.position = _cell_pos(hit.y, hit.x)
		r.size = Vector2(_cell, _cell)
		r.add_theme_stylebox_override("panel",
			UITheme.flat(Color(WeaponSystem.WEAPON_COLOR, 0.42), 6, 0, 2, Color.WHITE))
		_arrow_layer.add_child(r)
		_swing_preview.append(r)
	if not path.is_empty():
		var line := _ray_line(path["points"], Color.WHITE)
		_arrow_layer.add_child(line)
		_swing_preview.append(line)

func _clear_swing_preview() -> void:
	for r in _swing_preview:
		if is_instance_valid(r):
			r.queue_free()
	_swing_preview.clear()

# FLASH WHAT THE LAST SWING HIT (§12), ONCE, AND LEAVE NOTHING BEHIND (the owner,
# 11 Nov 2026: "just flash the area that was attacked, don't keep the highlighted
# boxes there"). Each square a strike covered lights in the weapon's orange and
# fades out over STRIKE_FLASH_SEC; with more than one strike, the strike's number
# rides the first square it covered for the same instant. The squares used to
# hold until the board next moved, and a board left lit under the bodies a swing
# hit read as those bodies still being marked for something.
#
# Only a record that is NEW since the last paint flashes — a repaint for any
# other reason draws nothing.
func _draw_last_strike() -> void:
	var rec: Dictionary = GameLoop2.last_strike
	if rec.is_empty():
		_drawn_strike = {}
		return
	var fresh: bool = not is_same(rec, _drawn_strike)
	_drawn_strike = rec
	if not fresh or _flash_layer == null:
		return
	var strikes: Array = rec.get("strikes", [])
	var numbered: bool = strikes.size() > 1
	var painted: Dictionary = {}
	var nodes: Array = []
	for i in range(strikes.size()):
		var cells: Array = (strikes[i] as Dictionary).get("cells", [])
		# A RAY IS SHOWN BY ITS LINE, not by the squares it lit (owner, 5 Nov
		# 2026): the line draws itself from the hero outward when the ray goes off,
		# holds a moment and fades.
		var ray: Array = (strikes[i] as Dictionary).get("ray", [])
		if ray.size() >= 2:
			var line := _ray_line(ray, WeaponSystem.WEAPON_COLOR.lightened(0.25))
			_flash_layer.add_child(line)
			if is_inside_tree():
				line.grow = 0.0
				var t: Tween = line.create_tween()
				t.tween_property(line, "grow", 1.0, RAY_DRAW_SEC).set_trans(Tween.TRANS_SINE)
				t.tween_interval(RAY_HOLD_SEC)
				t.tween_property(line, "modulate:a", 0.0, RAY_FADE_SEC)
				t.tween_callback(line.queue_free)
			else:
				line.queue_free()
			continue
		for cell in cells:
			if not GameLoop2._on_board(cell.x, cell.y):
				continue
			if not painted.has(cell):
				painted[cell] = true
				var r := Panel.new()
				r.mouse_filter = Control.MOUSE_FILTER_IGNORE
				r.position = _cell_pos(cell.y, cell.x)
				r.size = Vector2(_cell, _cell)
				r.add_theme_stylebox_override("panel",
					UITheme.flat(Color(WeaponSystem.WEAPON_COLOR, 0.55), 6, 0, 4,
						WeaponSystem.WEAPON_COLOR.lightened(0.25)))
				_flash_layer.add_child(r)
				nodes.append(r)
		if numbered and not cells.is_empty():
			var first: Vector2i = cells[0]
			if GameLoop2._on_board(first.x, first.y):
				var tag := _corner_badge(str(i + 1), WeaponSystem.WEAPON_COLOR,
					UITheme.FONT_HEAD)
				tag.add_theme_color_override("font_color", WeaponSystem.WEAPON_COLOR.lightened(0.35))
				tag.position = _cell_pos(first.y, first.x) + Vector2(6 + 16 * (i % 3), 4)
				_flash_layer.add_child(tag)
				nodes.append(tag)
	for n: Control in nodes:
		# Out of the tree (a headless test that never renders) there is no tween to
		# run, so the flash is simply over.
		if not is_inside_tree():
			n.queue_free()
			continue
		var t: Tween = n.create_tween()
		t.tween_property(n, "modulate:a", 0.0, STRIKE_FLASH_SEC) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		t.tween_callback(n.queue_free)

# What one lit square promises, for its own tooltip. The bomb's version is asked
# of the loop (`bomb_cell_hint`) so the picker and the rule can't drift; an item's
# is its own name, since what it does is written on its card.
func _target_cell_hint(cell: Vector2i) -> String:
	match aim_use():
		&"bomb":
			var entry: Dictionary = _entry_at(cell)
			if not entry.is_empty():
				return GameLoop2.bomb_hint(entry.get("enemy"))
			return GameLoop2.bomb_cell_hint(cell)
		&"item":
			return "Aim %s here (column %d, row %d)." % [
				aiming_item.display_name, cell.x, cell.y + 1]
		&"loot":
			if WeaponSystem.is_weapon(throwing_loot):
				return "Swing %s here (column %d, row %d) — %d Stun." % [
					LootSystem.display_name(throwing_loot), cell.x, cell.y + 1,
					WeaponSystem.stun_for(_throw_index) if _throw_index >= 0
						else int(WeaponSystem.def(throwing_loot).stun)]
			return "%s %s here (column %d, row %d)." % [_aim_verb(throwing_loot),
				LootSystem.display_name(throwing_loot), cell.x, cell.y + 1]
	return ""

# What the armed piece is DONE with, in the words its own button uses: a weapon is
# swung, a wand zapped, a card played, and only a potion is thrown.
func _aim_verb(entry: Dictionary) -> String:
	if LootSystem.is_weapon(entry):
		return "Swing"
	if LootSystem.is_wand(entry):
		return "Zap"
	if String(entry.get("type", "")) == "card":
		return "Play"
	return "Throw"

# The stack entry whose footprint covers `cell`, or {} for bare ground. First
# match wins — footprints don't overlap (`occupancy`), so there is only ever one.
func _entry_at(cell: Vector2i) -> Dictionary:
	for entry in GameLoop2.stack:
		if GameLoop2.entry_cells(entry).has(cell):
			return entry
	return {}

# A cell picked while a ground-aiming verb was armed. The board lets go of the
# verb first, exactly as `click_enemy` does with a body-aimed one: what it costs
# and whether it lands is the overworld's, and a board still holding a spent relic
# would be one press from firing it again.
#
# A BOMB CLICKED ON AN OCCUPIED SQUARE is still a bomb aimed at that BODY, routed
# through `bomb_requested` like a click on the body itself. The two are the same
# press to the player, and only the body-aimed path carries the target through to
# the blast — which is what a boss (immune to the damage, stunnable by Sticky
# Bombs) and the `bomb_used` trigger read.
# --- putting a piece down (§8.2) ------------------------------------------

# The grid square under `at` (in the field's own coordinates), or OFF_FIELD for
# the gutter between squares and anything off the grid.
func cell_at(at: Vector2) -> Vector2i:
	if _cell_step <= 0:
		return GameLoop2.OFF_FIELD
	var col: int = int(floor(at.x / _cell_step)) + 1
	var row: int = int(floor(at.y / _cell_step))
	if col < 1 or col > GameLoop2.grid_cols() or row < 0 or row >= GameLoop2.grid_rows():
		return GameLoop2.OFF_FIELD
	var inside: Vector2 = at - _cell_pos(row, col)
	if inside.x > _cell or inside.y > _cell:
		return GameLoop2.OFF_FIELD
	return Vector2i(col, row)

# The square under a VIEWPORT point (a mouse position), or OFF_FIELD.
func cell_at_screen(at: Vector2) -> Vector2i:
	if _field == null or not is_instance_valid(_field):
		return GameLoop2.OFF_FIELD
	return cell_at(_field.get_global_transform_with_canvas().affine_inverse() * at)

# Whether `cell` is bare ground a piece can be put down on: on the grid, with no
# body standing in it, no unit on it and nothing already lying there.
static func is_free_floor(cell: Vector2i) -> bool:
	if cell == GameLoop2.OFF_FIELD or GameLoop2.run_over:
		return false
	if cell.x < 1 or cell.x > GameLoop2.grid_cols() or cell.y < 0 \
			or cell.y >= GameLoop2.grid_rows():
		return false
	return not GameLoop2.occupancy().has(cell) and not GameLoop2.has_drop(cell) \
		and not GameLoop2.units.has(cell)

# A PIECE OUT OF THE PACK, and only that: `loot_move` is the pack's own payload.
# A piece off the floor is already on the floor, an offer from a table was never
# yours to put down, and a bag is the pack's shape rather than something in it.
#
# …OR A PIECE ALREADY ON THE FLOOR, moved to another bare square (owner, 5 Nov
# 2026: "the player should be able to move loot from grid space to grid space").
# That is FloorLoot's own payload — a `loot_take` carrying the `floor` square it
# was lifted from — and it lands through GameLoop2.move_drop.
func _can_put_down(at: Vector2, data: Variant) -> bool:
	if not (data is Dictionary) or is_aiming():
		return false
	var kind: String = String(data.get("kind", ""))
	if kind == "loot_take" and data.get("floor") is Vector2i:
		var to: Vector2i = cell_at(at)
		return to != data["floor"] and is_free_floor(to)
	var index: int = int(data.get("index", -1))
	if kind != "loot_move" or index < 0:
		return false
	# A CURSE CARD never leaves the pack (docs/loot-passives.md §18).
	if index < GameState.loot_items.size() \
			and not GameState.can_leave_pack(GameState.loot_items[index]):
		return false
	return is_free_floor(cell_at(at))

func _put_down(at: Vector2, data: Variant) -> void:
	if not _can_put_down(at, data):
		return
	if String(data.get("kind", "")) == "loot_take":
		if GameLoop2.move_drop(data["floor"], cell_at(at)):
			refresh()
		return
	loot_put_down.emit(int(data.get("index", -1)), cell_at(at))

func _click_cell(cell: Vector2i) -> void:
	match aim_use():
		&"bomb":
			_take_aim()
			var entry: Dictionary = _entry_at(cell)
			if not entry.is_empty():
				bomb_requested.emit(int(entry.get("instance", 0)))
			else:
				bomb_cell_requested.emit(cell)
		&"loot":
			var thrown: Dictionary = _take_aim()
			var at: int = _loot_aim_index(thrown)
			# Gone from the pack since the last redraw asked (`_check_aim`): put
			# away, never landed as a loose piece nobody holds.
			if _loot_aim_carried(thrown) and at < 0:
				loot_throw_cancelled.emit(thrown.get("entry", {}), -1)
				refresh()
				return
			loot_thrown_at_cell.emit(thrown.get("entry", {}), at, cell)
		&"item":
			item_aimed_at_cell.emit(_take_aim().get("item"), cell)
		_:
			return
	refresh()

# --- the push arrows -------------------------------------------------------

# Edge of an arrow button, and the gap between it and the body it belongs to.
const ARROW_SIZE: int = 30
const ARROW_GAP: int = 3

# One arrow per direction the selected body could actually be shoved in, laid
# against the matching side of its footprint's bounding box. Nothing is drawn
# unless a push is armed AND a target is picked, so the board is unchanged the
# rest of the time.
#
# A target with no legal direction at all (boxed in on all four sides) says so in
# words instead — an empty board around a selected enemy would otherwise read as
# "the arrows haven't appeared yet".
func _refresh_push_arrows() -> void:
	if _arrow_layer == null:
		return
	_refresh_frozen_arrows()
	if not push_mode or push_target <= 0:
		return
	var entry: Dictionary = _stack_entry(push_target)
	var e: GoalEnemyData = entry.get("enemy") if not entry.is_empty() else null
	if e == null:
		return
	var row: int = int(entry.get("row", 0))
	var col: int = int(entry.get("col", GameLoop2.spawn_col()))
	var span: Vector2 = _span_size(e.footprint_rows(), e.footprint_cols())
	var centre: Vector2 = _cell_pos(row, col) + span * 0.5
	var dirs: Array = GameLoop2.push_directions(push_target)
	var who: String = GameLoop2.entry_name(entry)
	if dirs.is_empty():
		_arrow_layer.add_child(_no_room_note(centre, e, who))
		return
	for dir: Vector2i in dirs:
		# Never both axes at once, so each side of the box is offset on its own.
		var at := Vector2(
			centre.x + float(dir.x) * (span.x * 0.5 + ARROW_SIZE * 0.5 + ARROW_GAP),
			centre.y + float(dir.y) * (span.y * 0.5 + ARROW_SIZE * 0.5 + ARROW_GAP))
		_arrow_layer.add_child(_push_arrow(dir, at, e, who))

# Column 1 is the lane nearest the hero and the hero is drawn to the LEFT of the
# board, so a push BACK (col + 1) travels right across the screen. These glyphs
# are the screen directions, not the grid's.
func push_arrow_glyph(dir: Vector2i) -> String:
	if dir == GameLoop2.PUSH_FORWARD:
		return "◀"
	if dir == GameLoop2.PUSH_UP:
		return "▲"
	if dir == GameLoop2.PUSH_DOWN:
		return "▼"
	return "▶"

# What spending the charge this way actually buys, per direction — the arrows are
# the only place the four are told apart, so each one says what it is for.
# `name` is the BODY's name where the caller has one (a phase can be somebody
# else, §7.6); a frozen unit has only its enemy, and names that.
func push_arrow_tip(dir: Vector2i, e: GoalEnemyData, name: String = "") -> String:
	var who: String = name if name != "" else (e.display_name if e != null else "it")
	if dir == GameLoop2.PUSH_FORWARD:
		return "Push %s 1 column closer. It clears the space behind it." % who
	if dir == GameLoop2.PUSH_UP or dir == GameLoop2.PUSH_DOWN:
		return "Push %s %s a lane. Enemies never change lanes on their own." % [
			who, "up" if dir == GameLoop2.PUSH_UP else "down"]
	return "Push %s 1 column back, so it takes longer to reach you." % who

func _push_arrow(dir: Vector2i, at: Vector2, e: GoalEnemyData, name: String = "") -> Button:
	var b := HoverButton.new()
	b.text = push_arrow_glyph(dir)
	b.tooltip_text = push_arrow_tip(dir, e, name)
	b.size = Vector2(ARROW_SIZE, ARROW_SIZE)
	b.position = at - Vector2(ARROW_SIZE, ARROW_SIZE) * 0.5
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
	b.add_theme_color_override("font_color", UITheme.ACCENT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_stylebox_override("normal",
		UITheme.flat(UITheme.BG.lerp(UITheme.ACCENT, 0.3), 6, 0, 2, UITheme.ACCENT))
	b.add_theme_stylebox_override("hover",
		UITheme.flat(UITheme.ACCENT.lerp(UITheme.BG, 0.35), 6, 0, 2, Color.WHITE))
	b.add_theme_stylebox_override("pressed",
		UITheme.flat(UITheme.ACCENT.lerp(UITheme.BG, 0.2), 6, 0, 2, Color.WHITE))
	b.set_meta("push_dir", dir)
	var inst: int = push_target
	b.pressed.connect(func():
		# Disarmed on the way out, so one press of Push spends at most one charge
		# and the arrows don't linger over a body that has already moved.
		_take_aim()
		push_requested.emit(inst, dir))
	return b

# The arrows round the frozen body picked by a click (`frozen_target`), one per
# direction it can go. The same buttons as Push's, pressing a different signal.
func _refresh_frozen_arrows() -> void:
	if frozen_target <= 0:
		return
	var cells: Array = GameLoop2.frozen_cells(frozen_target)
	if cells.is_empty() or not GameLoop2.frozen_pushable(cells[0]):
		frozen_target = 0
		return
	var free: bool = GameLoop2.frozen_pushes_left(cells[0]) > 0
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := Vector2i(-1, -1)
	for c: Vector2i in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	var span: Vector2 = _span_size(hi.y - lo.y + 1, hi.x - lo.x + 1)
	var centre: Vector2 = _cell_pos(lo.y, lo.x) + span * 0.5
	var e: GoalEnemyData = GameLoop2.frozen_enemy_at(cells[0])
	var dirs: Array = GameLoop2.frozen_push_directions(cells[0])
	if dirs.is_empty():
		if e != null:
			_arrow_layer.add_child(_no_room_note(centre, e))
		return
	var anchor: Vector2i = cells[0]
	for dir: Vector2i in dirs:
		var at := Vector2(
			centre.x + float(dir.x) * (span.x * 0.5 + ARROW_SIZE * 0.5 + ARROW_GAP),
			centre.y + float(dir.y) * (span.y * 0.5 + ARROW_SIZE * 0.5 + ARROW_GAP))
		var b: Button = _push_arrow(dir, at, e)
		for c in b.pressed.get_connections():
			b.pressed.disconnect(c["callable"])
		var reach: int = GameLoop2.frozen_push_reach(anchor, dir)
		b.tooltip_text = ("Slide the frozen %s %s this way. %s" % [
			e.display_name if e != null else "body", Plural.count(reach, "cell"),
			"Free, once." if free else "Costs 1 Push."])
		b.set_meta("frozen_group", frozen_target)
		b.pressed.connect(func():
			frozen_target = 0
			# A Push armed for this is spent by the slide, so it is put away.
			if push_mode:
				_take_aim()
			frozen_push_requested.emit(anchor, dir))
		_arrow_layer.add_child(b)

func _no_room_note(centre: Vector2, e: GoalEnemyData, name: String = "") -> Control:
	var l := Label.new()
	l.text = "boxed in"
	l.tooltip_text = "%s has no free cell on any side — nowhere to shove it." % (
		name if name != "" else e.display_name)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(90, 16)
	l.position = centre - Vector2(45, 8)
	l.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	l.add_theme_color_override("font_color", UITheme.DANGER)
	return l

# The accent colour for an enemy: red when it strikes on the next game reported,
# amber when it strikes on the one after, gold farther out.
#
# A BOSS IS CODED THE SAME WAY. It used to be one flat orange wherever it stood,
# which made the one body most worth watching the one whose colour said nothing
# about when it would hit. The ☠ disc (BOSS_ORANGE) is what marks it as a boss;
# `is_boss` is kept in the signature for the callers that pass it.
#
# `games` is how many games away its first strike is (GameLoop2.games_until_
# strike). Callers that don't have it pass nothing, and the colour falls back to
# reading the COLUMN as if enemies moved one square a game — which is true at one
# turn a game and a lie at three, so anything drawing the live board should hand
# the real number in.
const BOSS_ORANGE := Color(0.95, 0.55, 0.2)

static func threat_color(col: int, _is_boss: bool, games: int = -1) -> Color:
	var away: int = games if games >= 0 else maxi(0, col - 1)
	if away <= 0:
		return UITheme.DANGER
	if away == 1:
		return Color(1.0, 0.62, 0.24)
	return UITheme.GOLD

# Sort key for painting order: bodies lower on the board draw over the ones above
# them, so the bottom edge of the footprint leads, then its top edge, then column.
func _draw_order_key(entry: Dictionary) -> int:
	var e: GoalEnemyData = entry.get("enemy")
	var row: int = int(entry.get("row", 0))
	var rows: int = e.footprint_rows() if e != null else 1
	return (row + rows - 1) * 10000 + row * 100 + int(entry.get("col", 1))

# Add one enemy to the overlay, spanning its whole footprint. Each cell it fills
# gets a tinted frame (so a 2x3 L visibly reads as an L), the art is drawn across
# the FULL bounding box — never cropped to the solid cells, so the parts poking
# out of the shape stay visible — and ♥ health / ⚔ damage / status badges sit in
# the corners. The current (now-playing) enemy gets a thicker border.
func _add_enemy_node(entry: Dictionary) -> Control:
	var e: GoalEnemyData = entry.get("enemy")
	if e == null:
		return null
	var row: int = int(entry.get("row", 0))
	var col: int = int(entry.get("col", 1))
	var rows: int = e.footprint_rows()
	var cols: int = e.footprint_cols()
	var cells: Array = e.footprint_cells()
	var front: int = GameLoop2.grid_cols()
	for off in cells:
		front = mini(front, col + int(off.x))

	var accent: Color = threat_color(front, e.is_boss(), GameLoop2.lost_runs_until_strike(entry))
	# A STUNNED BODY COOLS TOWARD BLUE. The tint stays where the snowflake badge went
	# (§13.2) — a colour is not a symbol, and losing a turn is the one status worth reading
	# off the token at a glance rather than out of the strip under it. Asked as
	# "does this act", so it follows the `skip_turn` flag rather than a status name.
	if GameLoop2.is_stunned(entry):
		accent = accent.lerp(Color(0.5, 0.7, 1.0), 0.5)
	var inst: int = int(entry.get("instance", 0))
	var selected: bool = inst > 0 and inst == push_target

	# The node covers the bounding box, but only answers the mouse over the cells
	# the enemy really fills — an L's notch belongs to whoever stands in it.
	var node := FootprintControl.new()
	node.cells = cells
	node.cell_size = float(_cell)
	node.step = float(_cell_step)
	node.position = _cell_pos(row, col)
	node.size = _span_size(rows, cols)
	node.mouse_filter = Control.MOUSE_FILTER_STOP
	node.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	HoverCard.attach(node, enemy_hover(entry, e))
	node.set_meta("instance", inst)
	_enemy_layer.add_child(node)
	_enemy_nodes[inst] = node

	# One frame for the body: a rounded panel for a one-cell body, and for a bigger
	# one a single shape over its cells and the gutters between them, outlined round
	# the outside only (FootprintFrame).
	var frames: Array = []
	if cells.size() > 1:
		var shape := FootprintFrame.new()
		shape.name = "Footprint"
		shape.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shape.cell_size = float(_cell)
		shape.step = float(_cell_step)
		shape.size = _span_size(rows, cols)
		shape.set_cells(cells)
		node.add_child(shape)
		frames.append(shape)
	else:
		for off in cells:
			var frame := PanelContainer.new()
			frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
			frame.position = Vector2(off.x, off.y) * float(_cell_step)
			frame.size = Vector2(_cell, _cell)
			node.add_child(frame)
			frames.append(frame)
	# THE FLOOR IT IS STANDING ON (Ice), over its panel and under its picture —
	# the body stands on the ice, as in Crypt of the NecroDancer.
	for off in cells:
		var under: TileEffectData = GameLoop2.tile_at(Vector2i(col + off.x, row + off.y))
		if under != null and under.is_floor():
			node.add_child(_floor_tile(under, Vector2i(col + off.x, row + off.y),
				_cell_pos(row, col)))

	# Repainting this body is one callable, registered by instance, because the
	# board is no longer the only thing that lights an enemy up: the checklist
	# beside it highlights the bodies whose goals a row belongs to (see
	# `highlight`), and both routes have to end at the same paint.
	# THE LIT RING, drawn OVER the art (on the badge layer) rather than under it:
	# a sprite that fills its square covers the frame's own border, and a body lit
	# from the checklist — "this is the one that box will take down" — has to read
	# whatever its picture looks like. Filled in once the badge slot exists below.
	var rings: Array = []
	# …and the ring a body CHOSEN by a pick wears (Scare Monster, `body_pick`),
	# over the art for the same reason: the frame's own border is under the sprite.
	var pick_rings: Array = []
	# …and the ring a body that COULD be chosen wears while a pick is open. The
	# armed tint the frame takes (`_style_enemy_cell`) is under the art too, and a
	# Monkey that fills its square looked exactly like the Monkey beside it that
	# was not a choice (the owner's checklist groups, 11 Dec 2026: "click the enemy
	# they want to defeat" is only a pick if the board says which ones).
	var cand_rings: Array = []
	# …and the VEIL over a body that is NOT a choice while a pick is open. Every
	# body's frame is already red, orange or gold by its threat, so no ring colour
	# alone stands out among them; darkening the rest is what makes the choices
	# read as a set.
	var veils: Array = []
	var repaint := func() -> void:
		_style_enemy_cell(frames, accent,
			inst == push_target or (body_pick != null and body_pick.is_selected(inst)),
			_is_lit(inst), _armed.has(inst), _pushing.has(inst))
		for r in rings:
			if is_instance_valid(r):
				r.visible = _is_lit(inst)
		for r in pick_rings:
			if is_instance_valid(r):
				r.visible = body_pick != null and body_pick.is_selected(inst)
		for r in cand_rings:
			if is_instance_valid(r):
				r.visible = body_pick != null and _armed.has(inst) \
					and not body_pick.is_selected(inst)
		for r in veils:
			if is_instance_valid(r):
				r.visible = body_pick != null and not _armed.has(inst)
	_repaint_fns[inst] = repaint
	repaint.call()

	# Enemies are click-to-inspect: hovering brightens the outline to advertise it
	# and lifts the whole body above its neighbours so an overlapped enemy can be
	# seen in full; clicking selects it and opens its info card. The lift is a
	# reorder within the enemy layer, not a z_index, so a hovered body still stays
	# under the badges and under anything mounted above the battlefield.
	var resting_index: int = node.get_index()
	node.set_meta("resting_index", resting_index)
	# Both guards matter. `_repainting` catches the exit fired BY the repaint that
	# is deleting this node; the parent check catches a node already detached by
	# anything else, since move_child on a foster parent is equally invalid.
	var can_reorder := func() -> bool:
		return not _repainting and is_instance_valid(node) \
			and node.get_parent() == _enemy_layer
	node.mouse_entered.connect(func():
		if not can_reorder.call():
			return
		_hovered_instance = inst
		_enemy_layer.move_child(node, -1)
		repaint.call()
		_set_lifted(inst, true)
		enemy_hovered.emit(inst, true))
	node.mouse_exited.connect(func():
		if not can_reorder.call():
			return
		if _hovered_instance == inst:
			_hovered_instance = 0
		if not _highlighted.has(inst):
			_enemy_layer.move_child(node, mini(resting_index, _enemy_layer.get_child_count() - 1))
			_set_lifted(inst, false)
		repaint.call()
		enemy_hovered.emit(inst, false))
	node.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			click_enemy(inst, entry, front))

	# One full-rect holder so corner-anchored overlays position correctly. It's
	# also what the resolve animation hides while a ghost slides into place.
	var holder := Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_child(holder)
	node.set_meta("holder", holder)

	# Art (or a tinted silhouette when the enemy has no image) across the whole
	# bounding box, aspect preserved so nothing is squashed or cut off.
	var art := TextureRect.new()
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# THE PHASE'S picture (§7.6): a boss on its second body is a different portrait
	# of the same sheet row, and the board is where that is seen.
	var portrait: Texture2D = GameLoop2.entry_image(entry)
	if portrait != null:
		art.texture = portrait
		# Against the FOOTPRINT the art is drawn across, not one cell: a 100px
		# sprite over a 2x2 body is blown up, even though it is wider than a cell.
		var span: Vector2 = _span_size(e.footprint_rows(), e.footprint_cols())
		if UITheme.is_pixel_art(portrait, span) or UITheme.is_small_art(portrait):
			art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	else:
		# NO PICTURE: draw the body's INITIAL, which is how the games this one is
		# made of drew their monsters before anybody had art. It used to modulate
		# the TextureRect and stop there, which paints nothing at all — a
		# TextureRect with no texture has nothing to tint — so an artless body was
		# an empty square with badges floating in it. That was invisible while
		# every shipped row had a PNG and stopped being invisible the moment the
		# candidate rows landed: most of the roster has no art yet.
		art.modulate = accent
		holder.add_child(_initial_glyph(entry, accent))
	holder.add_child(art)

	# Badges go on the layer above every body, but stay pinned to the cells this
	# enemy holds (not to its nudged art), so they read as "this one's stats".
	var badges := Control.new()
	badges.position = node.position
	badges.size = node.size
	badges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_layer.add_child(badges)
	node.set_meta("badges", badges)
	var ring_box := StyleBoxFlat.new()
	ring_box.draw_center = false
	ring_box.border_color = LIT_RING
	ring_box.set_border_width_all(3)
	ring_box.set_corner_radius_all(6)
	# ONE OUTLINE ROUND THE WHOLE BODY, not a box per cell (the owner, 12 Nov 2026:
	# "when hovering over an enemy that is more than one square, make sure just the
	# outline of the enemy is shown not the boxes inside of it"). The body's own
	# frame has been one shape since Oct 2026; the ring lit over it on a hover was
	# still a square per cell, so a 2x2 body lit as four boxes. A body of more than
	# one cell rings with the same FootprintFrame its frame is, drawn hollow.
	if cells.size() > 1:
		var ring := FootprintFrame.new()
		ring.name = "LitRing"
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.cell_size = float(_cell)
		ring.step = float(_cell_step)
		ring.size = node.size
		ring.fill = Color(0, 0, 0, 0)
		ring.border = LIT_RING
		ring.width = 3.0
		ring.set_cells(cells)
		ring.visible = _is_lit(inst)
		badges.add_child(ring)
		rings.append(ring)
	else:
		for off in cells:
			var ring := Panel.new()
			ring.name = "LitRing"
			ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ring.position = Vector2(off.x, off.y) * float(_cell_step)
			ring.size = Vector2(_cell, _cell)
			ring.add_theme_stylebox_override("panel", ring_box)
			ring.visible = _is_lit(inst)
			badges.add_child(ring)
			rings.append(ring)
	if body_pick != null and cells.size() > 1:
		var chosen := FootprintFrame.new()
		chosen.name = "PickRing"
		chosen.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chosen.cell_size = float(_cell)
		chosen.step = float(_cell_step)
		chosen.size = node.size
		chosen.fill = Color(body_pick.accent, 0.3)
		chosen.border = body_pick.accent.lerp(Color.WHITE, 0.3)
		chosen.width = 4.0
		chosen.set_cells(cells)
		chosen.visible = body_pick.is_selected(inst)
		badges.add_child(chosen)
		pick_rings.append(chosen)
	elif body_pick != null:
		var pick_box := StyleBoxFlat.new()
		pick_box.bg_color = Color(body_pick.accent, 0.3)
		pick_box.border_color = body_pick.accent.lerp(Color.WHITE, 0.3)
		pick_box.set_border_width_all(4)
		pick_box.set_corner_radius_all(6)
		for off in cells:
			var chosen := Panel.new()
			chosen.name = "PickRing"
			chosen.mouse_filter = Control.MOUSE_FILTER_IGNORE
			chosen.position = Vector2(off.x, off.y) * float(_cell_step)
			chosen.size = Vector2(_cell, _cell)
			chosen.add_theme_stylebox_override("panel", pick_box)
			chosen.visible = body_pick.is_selected(inst)
			badges.add_child(chosen)
			pick_rings.append(chosen)
	if body_pick != null:
		cand_rings.append_array(_overlay_rings(badges, cells, node.size,
			body_pick.accent.lerp(Color.WHITE, 0.45), 3.0, Color(0, 0, 0, 0),
			"CandidateRing", _armed.has(inst) and not body_pick.is_selected(inst)))
		veils.append_array(_overlay_rings(badges, cells, node.size, Color(0, 0, 0, 0), 0.0,
			PICK_VEIL, "PickVeil", not _armed.has(inst)))
	_add_enemy_badges(badges, entry, e, accent, selected)
	return node

# What a body that is not a pick's choice is dimmed under while the pick is open.
const PICK_VEIL := Color(0.0, 0.0, 0.0, 0.6)

# An outline (or a veil, with `fill`) over a body's art, one shape round the whole
# footprint (see the lit ring above): a FootprintFrame for a body of several
# cells, a Panel for one.
func _overlay_rings(badges: Control, cells: Array, span: Vector2, border: Color,
		width: float, fill: Color, ring_name: String, shown: bool) -> Array:
	if cells.size() > 1:
		var ring := FootprintFrame.new()
		ring.name = ring_name
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.cell_size = float(_cell)
		ring.step = float(_cell_step)
		ring.size = span
		ring.fill = fill
		ring.border = border
		ring.width = width
		ring.set_cells(cells)
		ring.visible = shown
		badges.add_child(ring)
		return [ring]
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(int(width))
	box.set_corner_radius_all(6)
	var out: Array = []
	for off in cells:
		var ring := Panel.new()
		ring.name = ring_name
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.position = Vector2(off.x, off.y) * float(_cell_step)
		ring.size = Vector2(_cell, _cell)
		ring.add_theme_stylebox_override("panel", box)
		ring.visible = shown
		badges.add_child(ring)
		out.append(ring)
	return out

# A body with no picture, drawn as the letter it would have been in the games
# this one is played on top of: the first character of its name, in the accent
# the cell already uses, sized to the footprint so a 2x2 reads bigger than a 1x1.
#
# This is a PLACEHOLDER and it is meant to look like one — it is what says "this
# row has no art yet" rather than "this square is empty", which is the state the
# board was in for every artless body before it existed.
func _initial_glyph(entry: Dictionary, accent: Color) -> Control:
	var enemy: GoalEnemyData = entry.get("enemy")
	var name: String = GameLoop2.entry_name(entry)
	var label := Label.new()
	label.text = name.substr(0, 1).to_upper() if name != "" else "?"
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Half the shorter side of the footprint: big enough to read across the board,
	# small enough that a 3x3 does not overflow its own cells. The footprint is on
	# the RESOURCE — a body on the board carries no rows/cols of its own, and
	# `entry.get("rows", 1)` would have quietly answered 1 forever (BODY_KEYS).
	var rows: int = maxi(1, enemy.shape_rows if enemy != null else 1)
	var cols: int = maxi(1, enemy.shape_cols if enemy != null else 1)
	label.add_theme_font_size_override("font_size",
		maxi(UITheme.FONT_SUB, int(_cell * mini(rows, cols) * 0.5)))
	label.add_theme_color_override("font_color", accent)
	return label

# Badges for one enemy, laid out around the box it holds: health bottom-left,
# damage bottom-right, statuses under them, and the stun marker when frozen.
# `holder` is the enemy's slot on the badge layer, so these always draw in front
# of every body on the board. All non-blocking, so the enemy underneath still
# takes the click and shows its tooltip.
#
# Nothing is drawn over the top of the box but the boss's ☠, pulled out onto its
# top-left corner (see below). A boss skull and an "in 2"
# (how many games of walking a body that can't reach you yet still owes) used to
# sit across the head of the art, and between them they covered the part of the
# picture that identifies the enemy — on a 7x7 board's 46px cells, most of it.
# Neither fact is lost, and neither is worth a badge: a boss is already drawn in
# its ☠ disc and carries its portrait beside its name on
# the checklist, and the walking still owed is the body's COLUMN — the thing the
# player is looking straight at. (The hover used to say it in words as well. It
# doesn't; a sentence counting the squares between two things on screen is the
# board reading itself back.)
func _add_enemy_badges(holder: Control, entry: Dictionary, e: GoalEnemyData,
		_accent: Color, selected: bool) -> void:
	# What ONE LOST RUN would buy it (§3.2) — the live threat, since reporting a
	# game hands the board nothing out in the wilds.
	var strikes: int = GameLoop2.attacks_in_turns(entry)

	# ♥ health and ⚔ damage sit on the box's bottom EDGE rather than inside it, and
	# small: printed over the art at full size they covered the enemy you were
	# trying to recognise. Straddling the border puts them clear of the picture
	# while still obviously belonging to this body.
	# A FRACTION ONLY WHEN THERE IS ONE (docs/potions-design.md §4.6). Almost every
	# body on this board is at full Health and "♥1/1" is a badge saying the same
	# thing twice; a chipped one — or one a thrown Fruit Juice has GROWN — is
	# exactly the case the second number is for, and it was unreadable while the
	# ceiling was never written down.
	var hp: int = int(entry.get("health", e.health))
	var ceiling: int = GameLoop2.entry_max_health(entry)
	var hp_text: String = "♥%d" % hp if hp >= ceiling else "♥%d/%d" % [hp, ceiling]
	var dmg_text: String = _damage_badge_text(entry, strikes)
	var shield: int = GameLoop2.enemy_shield(entry)
	var row_texts: Array = [hp_text, dmg_text]
	if shield > 0:
		row_texts.append("🛡%d" % shield)
	# KEPT INSIDE THE BODY'S OWN WIDTH. The row used to be as wide as its badges at
	# the cell's font, and on a narrow body (a one-cell body on a crowded board, a
	# chipped "♥2/3" beside a "⚔3×2") it hung out past both side edges and over the
	# neighbours' numbers. The font steps down until the row fits the footprint.
	var stat_font: int = fit_stat_font(row_texts, holder.size.x, stat_badge_font(_cell))
	var hp_lbl := _stat_badge(hp_text, HP_BADGE, stat_font)

	# Damage per swing, and — on the rare body that gets more than one swing out of
	# a single turn — how many that is: "⚔3 ×2". The two numbers are one fact ("it
	# hits you twice for 3"), so they read as one badge instead of the count
	# sitting over the art.
	var dmg_lbl := _stat_badge(dmg_text,
		UITheme.DANGER.lerp(Color.WHITE, 0.45) if strikes > 1 else DMG_BADGE, stat_font)
	Cosmetics.as_damage(dmg_lbl)   # its ⚔ is damage: a worn damage icon stands in

	# The two go in ONE ROW, not one in each bottom corner, and that is a bug fix.
	# Anchored separately, each badge grew from its own corner inwards — so the
	# moment an enemy got a second swing, "⚔3 ×2" grew left across the box and
	# printed itself straight over the ♥ in the other corner. The health, which is
	# the number you are reading to decide whether it dies this game, was the one
	# that lost. It happened exactly when it mattered most: multi-swing means the
	# Amulet is close and the board is at its widest, so the cells are at their
	# SMALLEST (46px at 7x7) and the damage badge is at its LONGEST.
	#
	# A row can't overlap itself. Health takes the left, an expanding spacer eats
	# whatever is left over, damage takes the right — identical to the old corners
	# whenever both fit, and when they don't they sit side by side and overhang
	# the box together instead of one erasing the other.
	# NAMED, like the other two containers below. They are all HBoxContainers on the
	# same holder, so "the last HBoxContainer" is not an identity — it silently
	# became the wrong node the moment a third one was added.
	var stat_row := HBoxContainer.new()
	stat_row.name = "StatRow"
	stat_row.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	stat_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stat_row.add_child(hp_lbl)
	# A Dexterity shield goes next to the Health it is standing in front of, and
	# only when there is one to spend (§13.4). It is the number that decides
	# whether meeting this body's goal kills it, so it belongs beside the ♥ rather
	# than under the status pips — the pip says the body HAS Dexterity, this says
	# how much of it is left.
	if shield > 0:
		stat_row.add_child(_stat_badge("🛡%d" % shield, SHIELD_BLUE, stat_font))
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_row.add_child(gap)
	stat_row.add_child(dmg_lbl)
	# BOTTOM_WIDE: the row spans the body's full width, so "left corner" and
	# "right corner" are still where the two numbers land on anything roomy.
	stat_row.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE,
		Control.PRESET_MODE_MINSIZE, -stat_badge_drop(stat_font))
	# The preset's margin is applied to EVERY side, so the drop meant for the
	# bottom edge also pushed the row out past both side edges by the same amount
	# — over the neighbours' numbers. The sides go back to the body's own edges.
	stat_row.offset_left = 0
	stat_row.offset_right = 0
	holder.add_child(stat_row)

	# Statuses in the TOP-RIGHT corner (§13), in the corner row below. They used to
	# hang under the box, past the ♥/⚔ row, and the owner (28 Oct 2026) saw what
	# that cost: "lets have the statuses on enemies show on the top right so it
	# cuts off less things". Under the box, the strip ran into the gutter and over
	# the head of whatever stood in the cell below; in the corner it sits on this
	# body's own frame, the one place the rest of the board does not need.
	#
	# STUN BY ITS OWN ICON, EVERYTHING ELSE AS AN ARROW (the owner, 15 Nov 2026:
	# "stun, and the arrows should be there. i meant stun should be the only
	# specific status there"). The ▲/▼ (11 Nov) stays for the rest — one ▲ if any
	# other status is a buff, one ▼ if any is a debuff — and Stun, the one that
	# changes what the body does THIS turn, is its own pip with its stacks. Every
	# status, Stun included, is named with its stacks on the hover (`enemy_hover`).
	var statuses: Array = GameLoop2.enemy_statuses(entry)
	var strip: HBoxContainer = null
	var stun_row: Dictionary = {}
	var others: Array = []
	for row in statuses:
		var sd: StatusData = row.get("status")
		if sd != null and sd.id == STUN_STATUS:
			stun_row = row
		else:
			others.append(row)
	if not statuses.is_empty():
		strip = HBoxContainer.new()
		strip.name = STATUS_STRIP_NAME
		strip.add_theme_constant_override("separation", UITheme.GAP_NONE)
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not stun_row.is_empty():
			var pip := _status_pip(stun_row["status"], int(stun_row["stacks"]),
				StatusData.ENEMY, STATUS_PIP_ENEMY, false, int(stun_row.get("games", 0)))
			pip.name = "StatusStun"
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			strip.add_child(pip)
		var arrows: Dictionary = status_arrows(others)
		if arrows["up"]:
			var up := _corner_badge("▲", STATUS_UP, STATUS_PIP_ENEMY)
			up.name = "StatusUp"
			up.add_theme_color_override("font_color", STATUS_UP)
			strip.add_child(up)
		if arrows["down"]:
			var down := _corner_badge("▼", STATUS_DOWN, STATUS_PIP_ENEMY)
			down.name = "StatusDown"
			down.add_theme_color_override("font_color", STATUS_DOWN)
			strip.add_child(down)

	# NO SNOWFLAKE CORNER BADGE ANY MORE (§13.2). Stun was the board's own counter
	# with a symbol of its own, and it is an ordinary status now — so it is drawn in the
	# status strip in the top-right corner with its own art, beside Burn and Marked, and the
	# board has one place statuses live instead of one place plus an exception. What
	# stays is the cooled accent above: that is a property of the TOKEN rather than a
	# second listing of the same fact.

	# THE TOP-RIGHT CORNER, and there are two things that want it: the ⚠ that says
	# this body has an ability (§7.6) and the ▸ that says the toolbar's verbs are
	# aimed at it. They go in ONE ROW rather than both anchored to the same corner,
	# for the same reason the health and damage badges do — two labels anchored to
	# one corner draw over each other, and the one that loses is whichever the
	# player was reading.
	#
	# Deliberately not over the middle of the art: the rule this file keeps is that
	# nothing covers the part of the picture that identifies the enemy.
	# The badges are built FIRST and the row only exists if there is one to put in
	# it. Building the container up front and discarding it when empty leaks a
	# Control per body per repaint — which on a board redrawn on every hover is
	# thousands of orphans across a test run.
	var marks: Array = []
	if selected:
		marks.append(_corner_badge("▸", UITheme.ACCENT))
	# NO "!" FOR AN ABILITY ANY MORE (the owner, 11 Nov 2026). The hover and the
	# card still head the abilities with ⚠, which is where they are read.
	# The statuses go in the same row, to the LEFT of the marks: the ! and ▸ keep
	# the very corner they have always had, and the pips run inward from them.
	if strip != null or not marks.is_empty():
		var corner := HBoxContainer.new()
		corner.name = "CornerMarks"
		corner.add_theme_constant_override("separation", UITheme.GAP_HAIR)
		corner.alignment = BoxContainer.ALIGNMENT_END
		corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if strip != null:
			strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			corner.add_child(strip)
		for m in marks:
			corner.add_child(m)
		corner.set_anchors_and_offsets_preset(
			Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 2)
		# A row that outgrows the box grows INWARD, toward the art, rather than out
		# past the right edge over the neighbour's corner.
		corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		holder.add_child(corner)

	# THE BOSS SKULL, top-left — the one mark this file lets back over the top of
	# the art. It was taken off once for covering the head of the picture; it is
	# back because "which one is the boss" is a question asked of the whole board
	# at a glance, and the boss's orange ring alone did not answer it among a
	# crowd of red ones. It is kept to the CORNER, and pulled half out past it
	# (the negative inset), so it sits on the frame rather than on the face.
	#
	# ON A DISC, not bare: a bare glyph over art is only as legible as the art
	# behind it lets it be, and on a pale boss it all but vanished. The disc is
	# the boss's own orange, rimmed in the board's dark, and the skull is drawn
	# DARK on it: at this size the glyph's strokes are a pixel or two wide, and a
	# light skull on a dark disc anti-aliased down to grey on grey.
	if e.is_boss():
		var skull := PanelContainer.new()
		skull.name = "BossSkull"
		skull.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var disc := StyleBoxFlat.new()
		disc.bg_color = BOSS_ORANGE
		disc.border_color = Color(UITheme.WELL, 0.94)
		disc.set_border_width_all(2)
		disc.set_corner_radius_all(BOSS_SKULL_FONT)
		disc.content_margin_left = 3
		disc.content_margin_right = 3
		disc.content_margin_top = 0
		disc.content_margin_bottom = 1
		disc.anti_aliasing = true
		skull.add_theme_stylebox_override("panel", disc)
		var glyph := _corner_badge("☠", BOSS_SKULL, BOSS_SKULL_FONT)
		glyph.add_theme_color_override("font_color", BOSS_SKULL)
		glyph.add_theme_constant_override("outline_size", 0)
		glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		skull.add_child(glyph)
		skull.set_anchors_and_offsets_preset(
			Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE, -BOSS_SKULL_INSET)
		holder.add_child(skull)

# The ⚔ badge: damage per swing, with the count appended when one turn of the
# board gives this body more than one. One swing needs no "x1" — that's the
# normal case and printing it everywhere is noise.
func _damage_badge_text(entry: Dictionary, strikes: int) -> String:
	# GameLoop2.enemy_damage, not the enemy's authored damage: a Strength stack is
	# a real +1 on every swing (§13.4), and a badge quoting the base stat would be
	# telling the player the board is safer than it is.
	var dmg: int = GameLoop2.enemy_damage(entry)
	# "×" and no space: on a 46px cell every character of this badge is width the
	# health beside it doesn't get.
	if strikes > 1:
		return "⚔%d×%d" % [dmg, strikes]
	return "⚔%d" % dmg

# What this enemy does on the next game you report, in a sentence: how many
# swings it gets and for how much, or how many games of walking it still owes.
# The badge is the glance; this is the answer when the glance isn't enough.
# The hover model for one body on the board: the condensed version of the card
# its click opens (EnemyInfoCard).
#
# What survives the condensing is what changes a decision in the next few
# seconds: WHO it is (the art and the name, in its threat colour), WHAT IS ON IT
# (its statuses, as pips — three of them are three lines of prose and one glance
# of icons), and WHEN IT SWINGS. Its goal rides along because that is the thing
# you are being asked to go and do. Everything else — the full stat block, the
# position, the verbs — is a click away and stays there.
const ENEMY_HOVER_ART := 112
func enemy_hover(entry: Dictionary, e: GoalEnemyData) -> Dictionary:
	# THE COUNTDOWN, in lost runs (§7.4) — here and on the card, never over the
	# body. A lost run is the only thing that moves the board now, so a body's
	# column IS its countdown; the hover says it in words for the player who would
	# rather not count squares, and the board keeps its art clear.
	var pips: Array = []
	for row in GameLoop2.enemy_statuses(entry):
		var status: StatusData = row["status"]
		if status == null:
			continue
		pips.append({
			"art": Cosmetics.status_art(status),
			"text": "%s %d" % [status.display_name, int(row["stacks"])],
			"good": status.is_bonus(StatusData.ENEMY) or status.is_goal(StatusData.ENEMY) \
				or status.is_every_game(StatusData.ENEMY),
		})
	# Stun needs no pip of its own: the loop above draws every status the body is
	# carrying, and Stun has been one of them since §13.2.

	var sub: String = "☠ boss" if e.is_boss() else ""
	# A multi-phase boss says which body of itself this is (§7.6) — the goal below
	# is the PHASE's goal, and "why is it asking for something else now" needs its
	# answer where the goal is read.
	var phase: String = GameLoop2.phase_note(entry)
	if phase != "":
		sub = phase if sub == "" else "%s · %s" % [sub, phase]

	# THE ABILITIES, in full (§7.6). The ⚠ on the board says there is something to
	# know; this is where it gets said, because a hover is what the player reaches
	# for before deciding and an ability changes that decision more than any number
	# on the body does — how far it can reach, what its swing drags along, what
	# happens on the square when it dies.
	#
	# Read off the ENTRY, so an Illusion granted at runtime is named here exactly
	# like an ability the sheet authored. That is the whole point of naming them:
	# an illusion that reads like an ordinary enemy is a goal the player will go
	# and spend a real evening on.
	# TWO HEADERS, because this card carries two kinds of fact and they are not
	# the same kind of thing: the GOAL is what you must go and do, the ABILITIES
	# are what the body does to you meanwhile. Unlabelled they ran together as one
	# stack of sentences and the ⚠ was the only thing separating them. A body with
	# no abilities gets no Abilities header — an empty section is worse than none.
	var countdown: String = GameLoop2.strike_countdown_text(entry)
	var lines: Array = ["⏱  " + countdown.left(1).to_upper() + countdown.substr(1)]
	# A RITUAL UNDER WAY (§7.6) is a second clock, and the one that changes what
	# the goal below asks for — so it is said under the first, in turns.
	var ritual: String = ritual_text(entry)
	if ritual != "":
		lines.append("↻  " + ritual)
	lines.append_array([{"header": "Goals"}, GameLoop2.entry_goal(entry)])
	var ability_rows: Array = GameLoop2.ability_lines(entry)
	if not ability_rows.is_empty():
		lines.append({"header": "Abilities"})
		for row in ability_rows:
			lines.append("⚠  %s — %s" % [row["name"], row["text"]])

	return {
		"title": GameLoop2.entry_name(entry),
		"subtitle": sub,
		"accent": threat_color(int(entry.get("col", GameLoop2.spawn_col())), e.is_boss()),
		"art": GameLoop2.entry_image(entry),
		# BIGGER THAN ANY OTHER HOVER'S ART (the owner, 11 Nov 2026): a body on a
		# 7x7 board is 46px, and the hover is where it gets looked at properly.
		"art_size": ENEMY_HOVER_ART,
		"pips": pips,
		"lines": lines,
	}

# "Becomes the Tormentor after 2 more of its turns" — a Transformation Ritual
# under way, counted in the BODY's own turns (a stunned one is not one), or ""
# for a body with none. The hover and the enemy card both say it this way.
static func ritual_text(entry: Dictionary) -> String:
	var left: int = GameLoop2.ritual_turns_left(entry)
	var enemy: GoalEnemyData = entry.get("enemy")
	if left < 0 or enemy == null:
		return ""
	var next: String = enemy.name_at(GameLoop2.entry_phase(entry) + 1)
	if left == 0:
		return "Becomes the %s at the end of this turn" % next
	return "Becomes the %s after %s — kill it first and it never does" % [
		next, "its next turn" if left == 1 else "%d more of its turns" % left]

# THE SAME CARD FOR A BODY THAT IS NOT ON THE BOARD YET — the enemy waiting on a
# start card, which has no column (and so no countdown) but is otherwise the same
# enemy with the same goal and abilities. Drawn in the colour it will walk on in.
static func offered_enemy_hover(e: GoalEnemyData, note: String = "") -> Dictionary:
	var entry: Dictionary = {"enemy": e, "statuses": {}}
	var lines: Array = [{"header": "Goals"}, GameLoop2.entry_goal(entry)]
	var ability_rows: Array = GameLoop2.ability_lines(entry)
	if not ability_rows.is_empty():
		lines.append({"header": "Abilities"})
		for row in ability_rows:
			lines.append("⚠  %s — %s" % [row["name"], row["text"]])
	return {
		"title": e.display_name,
		"subtitle": "☠ boss" if e.is_boss() else "",
		"accent": threat_color(GameLoop2.spawn_col(), e.is_boss()),
		"art": e.image,
		"lines": lines,
		"note": note,
	}

# A single full-rect Control child of a cell PanelContainer, inside which art and
# corner-anchored overlays lay out freely (the PanelContainer stretches this one
# holder to fill; the holder itself imposes no layout on its children).
func _cell_holder(cell: PanelContainer) -> Control:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(holder)
	return holder

# A small pill label used for the health / damage / status badges on a cell.
# Just the hero block: the portrait, the health line, the status pips and the
# shield pips. Split out of refresh() and public, because this is now the ONLY
# place the player's own state is drawn — the overworld used to print it a second
# time in a HUD strip, and that strip repainted on every stat / vitals / pickup
# signal while the board waited for a full refresh. The signals come here now, and
# a pickup that moves Max Health shows on the hero the instant it lands.
func refresh_hero() -> void:
	if _hero_hp == null:
		return
	var hero_tex: Texture2D = _hero_texture()
	_hero_icon.texture = hero_tex
	UITheme.apply_crisp(_hero_icon, hero_tex)
	_paint_hero_cards()
	_paint_hp()
	_fill_status_strip(_hero_statuses, GameState.status_list(), StatusData.PLAYER,
		STATUS_PIP_HERO)
	_fill_shields()

# Who is on the board, for the two hovers. The frame is the character (their full
# card); the badge is the player — their name, who they play as, and what they add.
func _paint_hero_cards() -> void:
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	var pl: PlayerData = GameState.player()
	if _hero_badge != null:
		_hero_badge.player = pl
		_hero_badge.visible = shows_player()
		if shows_player():
			var lines: Array = []
			for m in pl.mechanics:
				lines.append("%s: %s" % [PlayerData.mechanic_name(m), PlayerData.mechanic_line(m)])
			if lines.is_empty():
				lines.append("No extra rules: the game as it is.")
			HoverCard.attach(_hero_badge, {"title": pl.display_name, "accent": UITheme.ACCENT,
				"subtitle": "Playing as %s" % ch.display_name if ch != null else "",
				"lines": lines})
	if _hero_frame == null:
		return
	if _hero_frame.has_meta(HoverCard.META):
		_hero_frame.remove_meta(HoverCard.META)
	_hero_frame.tooltip_text = ch.display_name if ch != null else ""
	_hero_frame.set_meta(&"character_card", ch != null)

# THE HERO'S PIPS — the shields over the portrait and the statuses beside them —
# ARE ONE SIZE. The two rows are read in one glance, and a shield drawn larger
# than a status would claim a rank over it that it does not have. Both were 22
# until the owner asked for bigger shields so the clock on a temporary one reads
# (26 Nov 2026), then for the two to match again (27 Nov 2026): at 22 the clock
# was held at TIMER_MIN, a 14 px smudge. Both are HERO_PIP now, and a clock on
# either is HERO_CLOCK of it (18 px) rather than the usual half.
const HERO_PIP := 30
const HERO_CLOCK := 0.6
const SHIELD_PIP := HERO_PIP

# One SPRITE per shield: each is one INSTANCE of damage it stops dead, whatever
# that instance was for (§3). Nothing is drawn hollow any more — a lost run
# doesn't spend them, so there is no "already used" state to show; a shield is
# there until something hits it.
#
# THE POOL THAT STAYS SITS CLOSEST TO THE PLAYER (§4.3), at the head of the row
# and BARE: the ones after it are TEMPORARY SHIELDS, expire with this game, and
# carry the clock badge that every temporary thing in the run carries. Position
# and badge say the same thing twice — the further from the portrait a shield is,
# the sooner it goes — which is what makes the row readable without its tooltip.
#
# PAST SHIELD_PIPS_MAX THE ROW IS COUNTED, NOT DRAWN (4 Dec 2026). One sprite per
# shield had no ceiling, and a run that stacks Shields — Dexterity on every gain,
# a pack of game-selected Shield pieces — reached a count where one repaint built
# hundreds of thousands of sprites in a frame and the game ran out of room for
# its own deferred calls and crashed (the play bot, twice). Above the ceiling each
# pool is ONE sprite with its count beside it, the way a status pip carries its
# stacks: still permanent first and bare, temporary after it with the clock.
const SHIELD_PIPS_MAX := 8
# What the row was last built from, so a repaint that changes nothing builds
# nothing: the hero is repainted on every stat and Health signal, several to a
# frame when a pack of pieces fires at once.
var _shields_drawn: String = ""

func _fill_shields() -> void:
	if _hero_shields == null:
		return
	var left: int = _shields_shown.x if _shields_shown.x >= 0 else GameState.shields
	var bonus: int = _shields_shown.y if _shields_shown.y >= 0 else GameState.bonus_shields
	var kept_art: Texture2D = Cosmetics.shield_art()
	var temp_art: Texture2D = Cosmetics.shield_art(true)
	var sig: String = "%d|%d|%d|%d|%s" % [left, bonus, kept_art.get_instance_id() if kept_art else 0,
		temp_art.get_instance_id() if temp_art else 0, UITheme.main_scale()]
	if sig != _shields_drawn:
		_shields_drawn = sig
		# remove_child BEFORE queue_free, for the same reason _fill_status_strip does
		# it: two refreshes in one frame would otherwise draw every shield twice.
		for child in _hero_shields.get_children():
			_hero_shields.remove_child(child)
			child.queue_free()
		var counted: bool = left + bonus > SHIELD_PIPS_MAX
		for _i in range(1 if counted and bonus > 0 else bonus):
			_hero_shields.add_child(UITheme.timed_art(kept_art, SHIELD_PIP, false))
		if counted and bonus > 0:
			_hero_shields.add_child(_shield_count(bonus))
		for _i in range(1 if counted and left > 0 else left):
			_hero_shields.add_child(UITheme.timed_art(temp_art, SHIELD_PIP, true, HERO_CLOCK))
		if counted and left > 0:
			_hero_shields.add_child(_shield_count(left))
	_hero_shields.visible = left + bonus > 0
	_hero_shields.tooltip_text = ("%s: each blocks one hit, and they expire when you "
		+ "report this game.") % GameState.temp_shields_text(left)
	if bonus > 0:
		_hero_shields.tooltip_text += ("\n%s last all run and break after the Temporary "
			+ "ones.") % GameState.shields_text(bonus)

# The "×N" beside a counted pool's one sprite. Not a shield itself, so it is
# marked and `standing_shields` passes over it.
func _shield_count(n: int) -> BadgeText:
	var l := _corner_badge("×%d" % n, Color.WHITE, UITheme.FONT_LEAD)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.set_meta(&"shield_count", true)
	return l

# --- status pips (§13) ----------------------------------------------------
#
# A status is art plus a stack count, on the body it is riding: under the hero's
# portrait for the player's own, under an enemy's box for its own. Both are the
# same chip so "what is on me" and "what is on that" read identically, and both
# carry the full StatusData tooltip rather than a truncated version of it.

# Icon edge for the hero's strip and for an enemy's, in px. The enemy board scales
# with the tier (fitted_cell) but the pips do not: a status is read, not measured,
# and shrinking it with the board makes it unreadable exactly when the board is
# busiest.
const STATUS_PIP_HERO := HERO_PIP
# Smaller than the hero's. It was 16 under the box, where two statuses covered
# the head of whatever stood below; 14 for the stream pass (at 11, with a 9px
# count, a status was a speck on a 1080p capture); and 12 since the strip moved to
# the top-right corner (28 Oct 2026, the owner: "make the icons a little
# smaller"), where it shares the frame with the ! and ▸ marks. The pip's hover
# still carries the whole status; the chip only has to say which.
const STATUS_PIP_ENEMY := 12

# How far the ♥ / ⚔ badges hang BELOW an enemy's box, and how far under them the
# status strip sits. Both are negative insets on a bottom-anchored preset, so the
# badges straddle the border and the statuses clear it entirely — the art keeps
# the whole cell to itself.
# The ⚠ that marks a body with an ability (§7.6). RED rather than the amber it
# started as, and a size up from the stat badges beside it: an ability is always
# something the player has to account for, the mark's whole job is to say "read
# this one before you decide", and at 11px in the same warm amber as ♥ and ⚔ it
# read as one more number on a corner full of them rather than as a warning.
const ABILITY_MARK := Color(1.0, 0.29, 0.25)
const ABILITY_FONT := 15
# The boss's ☠ in the top-left corner of its box: dark, on an orange disc (see
# _add_enemy_badges), a size up from the stat badges so it reads as a label on
# the body rather than as one more number.
const BOSS_SKULL := UITheme.WELL
const BOSS_SKULL_FONT := 15
const BOSS_SKULL_INSET := 7

# The band the "⚠ PREDATORY SCENT" turn counter is drawn in. It used to borrow
# ABILITY_MARK for its amber and now has its own copy of it — the two are
# different warnings on different surfaces, and the hunt banner is a full-width
# 28px line that does not need the small mark's shout.
const HUNT_BAND := Color(1.0, 0.78, 0.28)

const STAT_BADGE_DROP := 7

# THE ♥ / ⚔ BADGES ARE READ OFF A STREAM, so they are sized to the cell rather
# than fixed at the 10px they started at. At 10px, outlined white over the art,
# they were the smallest text on the page and a 1080p capture downscaled to a
# viewer's player turned them into specks — while they are the two numbers a
# viewer most wants ("does it die this game, and what does it hit for"). The
# step tracks the board: the small boards' 90px cells (CELL_MAX) take FONT_SUB,
# a 7x7's 46px cells FONT_BODY — still two points up on what every size had.
const HP_BADGE := Color(1.0, 0.55, 0.55)
const DMG_BADGE := Color(1.0, 0.8, 0.35)

static func stat_badge_font(cell: int) -> int:
	if cell >= 84:
		return UITheme.FONT_SUB
	if cell >= 64:
		return UITheme.FONT_LEAD
	if cell >= 52:
		return UITheme.FONT_LABEL
	return UITheme.FONT_BODY

# The largest font, from `start` down to FONT_TINY, at which a row of stat
# badges reading `texts` fits across `width` px (each pill's side margins and
# the row's hairline gaps included). FONT_TINY when nothing fits — the floor is
# what keeps the numbers readable at all.
#
# A SMALL FONT TAKES A TIGHTER PILL. On an 8-row board the cells are at CELL_MIN
# (44px), and "♥1" beside "⚔4" was 51px wide at FONT_TINY with the roomy margin:
# every body's damage hung over the square to its right, on exactly the boards
# with a body in it.
const STAT_PILL_MARGIN := 4
const STAT_PILL_MARGIN_SMALL := 1
static func stat_pill_margin(font_size: int) -> int:
	return STAT_PILL_MARGIN if font_size > UITheme.FONT_SMALL else STAT_PILL_MARGIN_SMALL

static func stat_row_width(texts: Array, font_size: int) -> float:
	var font: Font = UITheme.glyph_font()
	if font == null:
		font = ThemeDB.fallback_font
	var total: float = float(UITheme.GAP_HAIR) * maxf(0.0, texts.size() - 1)
	for t in texts:
		# As it will stand: a worn Health or damage icon is laid over room a little
		# wider than the glyph it replaces (Cosmetics.roomed).
		total += font.get_string_size(Cosmetics.roomed(String(t), font, font_size, true),
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x \
			+ (stat_pill_margin(font_size) + 1) * 2   # the margin and the 1px rim, each side
	return total

static func fit_stat_font(texts: Array, width: float, start: int) -> int:
	if width <= 0.0:
		return start
	var size: int = start
	while size > UITheme.FONT_TINY and stat_row_width(texts, size) > width:
		size -= 1
	return size

# How far the stat row hangs below the box: about half the pill, so it straddles
# the border at every size the way the 10px badge did at 7px.
static func stat_badge_drop(font: int) -> int:
	return STAT_BADGE_DROP + (font - UITheme.FONT_TINY) / 2 + 2

# One stat badge: the number in its own colour on an opaque dark pill rimmed in
# the same colour. The pill is what lets it carry colour at all — `_corner_badge`
# is white because bare text over 800-odd different pictures has nothing else it
# can rely on (see the note above it), and a backing it brings with it removes
# that constraint. It also gives each number an EDGE: two bodies standing side by
# side used to run their badges together into one string ("♥1.♥1").
#
# A BadgeText, not a Label (4 Dec 2026): styled exactly as the Label was — it
# reads the same theme overrides and draws the `normal` stylebox — but it shapes
# "♥1" once for the whole board rather than once per body per repaint, which on
# a crowded board was most of what a repaint cost (see BadgeText).
func _stat_badge(text: String, accent: Color, font_size: int) -> BadgeText:
	var l := BadgeText.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", accent.lerp(Color.WHITE, 0.3))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 2)
	var pill := UITheme.flat(Color(UITheme.WELL, 0.9), 4, 0, 1,
		accent.lerp(UITheme.BG, 0.25))
	pill.content_margin_left = stat_pill_margin(font_size)
	pill.content_margin_right = stat_pill_margin(font_size)
	l.add_theme_stylebox_override("normal", pill)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
# The status strip's node name on an enemy's badge layer. A const because it is an
# identity two files agree on: the board builds it and the tests look it up.
const STATUS_STRIP_NAME := "StatusStrip"
# The one status drawn on an enemy's body (the rest live on its hover).
const STUN_STATUS := &"stun"

# Which arrows a body's statuses add up to: `up` when any of them is a buff,
# `down` when any is a debuff. Static and public so a test can ask it.
const STATUS_UP := Color(0.45, 0.95, 0.55)
const STATUS_DOWN := Color(1.0, 0.45, 0.42)
static func status_arrows(rows: Array) -> Dictionary:
	var out: Dictionary = {"up": false, "down": false}
	for row in rows:
		var sd: StatusData = row.get("status")
		if sd == null:
			continue
		if sd.kind == &"debuff":
			out["down"] = true
		else:
			out["up"] = true
	return out

# One status chip: the art (or the name's first letter when art is missing) with
# its stack count, tinted by what this SIDE does — a `bonus` is an opportunity and
# reads gold, anything that taxes reads red.
func _status_pip(status: StatusData, stacks: int, which: StringName, size: int,
		nullified: bool = false, games: int = 0, any_time: bool = false) -> Control:
	var good: bool = status.is_bonus(which) or status.is_goal(which) or status.is_every_game(which)
	var tint: Color = UITheme.GOLD if good else UITheme.DANGER
	var chip := HoverPanel.new()
	chip.add_theme_stylebox_override("panel",
		UITheme.flat(tint.lerp(UITheme.BG, 0.75), 3, 1, 1, tint.lerp(UITheme.BORDER, 0.35)))
	HoverCard.attach(chip, status_hover(status, stacks, which, nullified, games, any_time))
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(row)
	if status.image != null:
		# THE CLOCK ON A BORROWED STATUS (docs/potions-design.md §5.3). `games` is
		# non-zero only for a row out of the timed layer, and that is the whole of
		# what the badge says: this one is going away. The hover still carries the
		# count — the corner is the flag, not the number.
		# The hero's clock matches the one on the shields beside it (HERO_CLOCK).
		var art := UITheme.timed_art(Cosmetics.status_art(status), size, games > 0,
			HERO_CLOCK if size == STATUS_PIP_HERO else UITheme.TIMER_FRACTION)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(art)
	var count := Label.new()
	count.text = str(stacks)
	count.add_theme_font_size_override("font_size",
		clampi(size - 3, UITheme.FONT_SMALL, UITheme.FONT_LEAD))
	count.add_theme_color_override("font_color", tint)
	count.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	count.add_theme_constant_override("outline_size", 3)
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(count)
	return chip

# The hover model for one status pip. A thin wrapper over StatusData's own
# `hover_card`, so the board, the enemy card and the hero strip cannot describe
# the same status differently.
# `any_time` is whether the body it rides answers its goal on the spot, which picks
# the wording of a clause that would otherwise ask for a promise (§13.1).
func status_hover(status: StatusData, stacks: int, which: StringName,
		nullified: bool = false, games: int = 0, any_time: bool = false) -> Dictionary:
	return status.hover_card(which, stacks, nullified, games, any_time)

# Fill `strip` with one pip per status in `rows` ([{status, stacks}]). Returns how
# many were drawn, so a caller can hide an empty strip rather than leave a gap.
# `dead` names the statuses this BODY nullifies — an `instead` on a boss (§7.1) —
# so the pip's hover says the way out is void here rather than promising one.
func _fill_status_strip(strip: HBoxContainer, rows: Array, which: StringName,
		size: int, dead: Dictionary = {}, any_time: bool = false) -> int:
	# remove_child BEFORE queue_free: queue_free only marks a node, leaving it a
	# child until the frame ends, so two refreshes in one frame (a status applied
	# during a resolve) would draw every pip twice.
	for child in strip.get_children():
		strip.remove_child(child)
		child.queue_free()
	for row in rows:
		var sd: StatusData = row["status"]
		# `games` rides the row from GameLoop2.enemy_statuses / GameState.status_list
		# (docs/potions-design.md §5.3), so a borrowed status's pip says so without
		# this strip knowing the timed layer exists.
		strip.add_child(_status_pip(sd, int(row["stacks"]), which, size,
			sd != null and dead.has(sd.id), int(row.get("games", 0)), any_time))
	strip.visible = not rows.is_empty()
	return rows.size()

# WHITE ON A BLACK OUTLINE, whatever `color` says — and `color` says a lot: every
# caller passes the shade its badge is nominally in (♥ pink, ⚔ gold, ◆ blue, the
# ability mark's red). None of them have ever been drawn in it. That is not a bug
# to fix wholesale: a badge sits ON the enemy art, over whatever colours the
# picture happens to be, and white-with-an-outline is the only pairing that stays
# legible over all 800-odd of them. The argument survives as what the badge MEANS
# rather than what it is painted, and the two badges that genuinely need their
# colour on screen — the multi-swing ⚔ and the ability ! — override it themselves
# at the call site, where the reason is written down.
#
# A BadgeText for the same reason the stat badges are: ▲ ▼ ▸ ☠ are all symbols the
# body font lacks, the expensive kind of text for a Label to shape.
func _corner_badge(text: String, color: Color, font_size: int = 12) -> BadgeText:
	var l := BadgeText.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# WHERE "off field" STANDS: right over the first waiting body, or right under one
# with a free lane below it. It stood above the whole column, and with a body in the
# top lane that is the foot of the difficulty strip: the words ran across its rim on
# a tall board (the test bot's pictures, 29 Dec 2026). With every lane waiting there
# is no other room, and it goes back up there.
const OFFGRID_LABEL_H := 16.0

func _offgrid_label_y() -> float:
	var tops: Array = []
	for c in _offgrid_box.get_children():
		if c != _offgrid_label and not c.is_queued_for_deletion():
			tops.append((c as Control).position.y)
	tops.sort()
	if not tops.is_empty() and float(tops[0]) < OFFGRID_LABEL_H:
		for i in range(tops.size()):
			var foot: float = float(tops[i]) + OFFGRID_TOKEN
			var next: float = float(tops[i + 1]) if i + 1 < tops.size() else _field_size().y
			if next - foot >= OFFGRID_LABEL_H:
				return foot
	return (float(tops[0]) if not tops.is_empty() else 0.0) - OFFGRID_LABEL_H - 2.0

# The rest of the off-field queue, counted rather than drawn (see refresh). A
# token-sized chip, so the lane's height does not depend on how many are behind
# it, with every name it stands for on the hover.
# The "+N" riding a lane's token: how many more wait behind it for that lane.
func _offgrid_more(rest: Array) -> Control:
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	chip.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.PANEL.lerp(UITheme.BG, 0.3), 5, 2, 1, UITheme.BORDER))
	var names: PackedStringArray = []
	for entry in rest:
		var who: String = GameLoop2.entry_name(entry)
		names.append(who if who != "" else "?")
	chip.tooltip_text = "Also waiting for this lane:\n" + "\n".join(names)
	var l := Label.new()
	l.text = "+%d" % rest.size()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
	l.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(l)
	return chip

# A token for an enemy that has no cell on the field: either the overflow queue,
# or the game you're playing right now (which enters the grid when you report it).
# Clickable like a grid cell, with the same hover cue.
func _offgrid_token(entry: Dictionary) -> Control:
	var e: GoalEnemyData = entry.get("enemy")
	var accent: Color = UITheme.GOLD
	var cell := HoverPanel.new()
	cell.custom_minimum_size = Vector2(44, 44)
	var inst: int = int(entry.get("instance", 0))
	var paint := func() -> void:
		var lit: bool = _is_lit(inst)
		var border: Color = accent.lerp(Color.WHITE, 0.55) if lit else accent.lerp(UITheme.BG, 0.25)
		var fill: Color = UITheme.PANEL.lerp(UITheme.BG, 0.3)
		if lit:
			fill = fill.lerp(Color.WHITE, 0.09)
		cell.add_theme_stylebox_override("panel", UITheme.flat(fill, 5, 2, 1, border))
	if e != null and inst > 0:
		_repaint_fns[inst] = paint
	paint.call()
	if e != null:
		cell.mouse_filter = Control.MOUSE_FILTER_STOP
		cell.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		# A body in the overflow lane gets the same card as one on the board — it is
		# the same enemy and the same question, and "why can't this one reach me" is
		# answered by the timing line either way.
		HoverCard.attach(cell, enemy_hover(entry, e))
		cell.mouse_entered.connect(func():
			_hovered_instance = inst
			paint.call()
			_show_queue_target(entry)
			enemy_hovered.emit(inst, true))
		cell.mouse_exited.connect(func():
			if _hovered_instance == inst:
				_hovered_instance = 0
			paint.call()
			_clear_queue_target()
			enemy_hovered.emit(inst, false))
		cell.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				click_enemy(inst, entry, GameLoop2.offgrid_col()))
		cell.set_meta("instance", inst)
		var holder := _cell_holder(cell)
		cell.set_meta("holder", holder)
		var art := TextureRect.new()
		art.set_anchors_preset(Control.PRESET_FULL_RECT)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# The PHASE's picture, like the board's own bodies (§7.6) — a body waiting
		# off the field is the same body it will be when it walks on.
		var portrait: Texture2D = GameLoop2.entry_image(entry)
		if portrait != null:
			art.texture = portrait
			art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		else:
			art.modulate = accent
		holder.add_child(art)
		# No "NOW PLAYING" tag. A body waiting in the overflow lane is a body
		# waiting in the overflow lane, whichever game walked it on.
	return cell

# WHERE A WAITING BODY WANTS TO GO, lit while its token is hovered: its footprint
# on the spawn column in the lane it waits beside (GameLoop2.queue_target_cells).
# Drawn on the strike layer, under anything that can be pressed, and never
# clickable.
var _queue_target: Array = []

func _show_queue_target(entry: Dictionary) -> void:
	_clear_queue_target()
	if _strike_layer == null:
		return
	for cell in GameLoop2.queue_target_cells(entry):
		var r := Panel.new()
		r.name = "QueueTarget"
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.position = _cell_pos(cell.y, cell.x)
		r.size = Vector2(_cell, _cell)
		r.add_theme_stylebox_override("panel",
			UITheme.flat(Color(UITheme.GOLD, 0.22), 6, 0, 2, UITheme.GOLD))
		_strike_layer.add_child(r)
		_queue_target.append(r)

func _clear_queue_target() -> void:
	for r in _queue_target:
		if is_instance_valid(r):
			r.queue_free()
	_queue_target.clear()

func queue_target_shown() -> int:
	return _queue_target.size()

# --- resolve animation ----------------------------------------------------

const FX_ATTACK_TIME: float = 0.55   # how long the front-line strike phase runs
const FX_SLIDE_TIME: float = 0.34    # how long the advance slide takes
# When a thrown damage number reaches the hero (its flight eases out over
# FX_ATTACK_TIME * 0.85, so it is most of the way there by this point): the moment
# a blow's shield breaks or its Health comes off.
const FX_IMPACT_TIME: float = FX_ATTACK_TIME * 0.45
# THE TAIL: the beat the playback is held open for after its last move lands.
#
# `animate_resolve` used to hand back the moment the last tween was scheduled to
# START finishing, and the host takes that number literally — `_hold_for_resolve`
# opens the end-of-run screen the instant it elapses. Two things were still on
# screen at that point. A damage number's own tween is SEQUENTIAL (rise, then
# fade, each FX_ATTACK_TIME * 0.85), so it lives roughly 1.7x the strike beat the
# schedule budgeted for it — and a killing blow is exactly the case where nothing
# slides afterwards to cover the difference, so the number that ended the run was
# wiped mid-float by the verdict. And even with the arithmetic right, a cut on the
# same frame as the last pixel of motion reads as a dropped frame rather than as
# an ending.
#
# So the playback is held for the longest thing it started (a strike's full number
# life beyond the beat already counted) plus a short breath to land on.
const FX_NUMBER_TAIL: float = FX_ATTACK_TIME * 0.7  # what a damage number outlives its beat by
const FX_END_BREATH: float = 0.45    # the pause on the finished board before the screen changes
# BODIES LEAVING AND ARRIVING. A body cleared at the hand-in and a body the end of
# the game stands up used to do neither on screen: one was simply absent from the
# repaint and the other simply present, and with nothing to animate the haul
# screen came straight down over the board — so the enemy a report spawned was
# spawned, in effect, off screen. Each now plays: the cleared fade and shrink
# where they stood, then the newcomers walk on from past the back edge.
const FX_DEPART_TIME: float = 0.35
const FX_ARRIVE_TIME: float = 0.45
# STAGGERED, NOT SIMULTANEOUS, when there are several. A crowd doing the same
# thing on the same frame reads as the board flickering; one after another reads
# as a line of bodies. The step shrinks as the crowd grows so a full board still
# plays in about a second (FX_STAGGER_BUDGET) rather than one beat per body.
const FX_STAGGER_STEP: float = 0.16
const FX_STAGGER_BUDGET: float = 0.9

# The gap between one body's beat and the next when `count` of them share it.
static func stagger_step(count: int) -> float:
	if count <= 1:
		return 0.0
	return minf(FX_STAGGER_STEP, FX_STAGGER_BUDGET / float(count - 1))

# A node's rect in the FX LAYER'S OWN SPACE rather than in global coordinates.
#
# Everything the resolve animation draws is positioned this way, and it has to
# be: the page re-lays out between the snapshot and the playback — reporting a
# game hides the whole offering above the board, and the host may scroll the page
# while the ghosts are still in flight — so a global rect captured before that
# shift points hundreds of pixels away from the board by the time something is
# drawn at it. The board's offset INSIDE the view never changes, so a local rect
# survives every one of those moves.
func _local_rect(node: Control) -> Rect2:
	var r: Rect2 = node.get_global_rect()
	if _fx_layer == null:
		return r
	return Rect2(r.position - _fx_layer.get_global_rect().position, r.size)

# Where every enemy is drawn right now: instance -> Rect2 (FX-layer space) of its
# cell or off-field token. Captured before a resolve and again after, so the
# difference is exactly the movement to animate.
func capture_positions() -> Dictionary:
	var out: Dictionary = {}
	if _battlefield == null:
		return out
	# The PICTURES go with the positions: a body cleared at the hand-in is gone
	# from the stack by the time the playback runs, and its fade-out still needs
	# something to fade (_play_departures).
	_captured_art.clear()
	for entry in GameLoop2.stack:
		var inst: int = int(entry.get("instance", 0))
		if inst > 0:
			_captured_art[inst] = GameLoop2.entry_image(entry)
	for inst in _enemy_nodes:
		var node: Control = _enemy_nodes[inst]
		if is_instance_valid(node):
			out[int(inst)] = _local_rect(node)
	if _offgrid_box != null:
		for tok in _offgrid_box.get_children():
			if tok.has_meta("instance") and int(tok.get_meta("instance")) > 0:
				out[int(tok.get_meta("instance"))] = _local_rect(tok)
	return out

# The holder Control of whichever node currently draws `instance`, so it can be
# hidden while its ghost slides in.
func _holder_for_instance(instance: int) -> Control:
	var node: Variant = _enemy_nodes.get(instance)
	if node != null and is_instance_valid(node) and node.has_meta("holder"):
		return node.get_meta("holder")
	if _offgrid_box != null:
		for tok in _offgrid_box.get_children():
			if tok.has_meta("instance") and int(tok.get_meta("instance")) == instance:
				return tok.get_meta("holder") if tok.has_meta("holder") else null
	return null

# The badge slot for `instance` on the badge layer (off-field tokens carry their
# own badges inline, so they have none here).
func _badges_for_instance(instance: int) -> Control:
	var node: Variant = _enemy_nodes.get(instance)
	if node != null and is_instance_valid(node) and node.has_meta("badges"):
		return node.get_meta("badges")
	return null

# The Health the board is currently SHOWING: the playback's number while one is
# running, the run's own the rest of the time. The host quotes this in its HUD so
# the two copies of the number never disagree mid-animation.
func shown_hp() -> int:
	return _hp_shown if _hp_shown >= 0 else GameState.hp

# The hero's Health line, and the HUD that follows it.
func _paint_hp() -> void:
	if _hero_hp == null:
		return
	_hero_hp.text = "♥ %d/%d" % [shown_hp(), GameState.max_hp]
	Cosmetics.apply_glyph(_hero_hp)   # a worn Health icon in place of the ♥
	shown_hp_changed.emit(shown_hp())

# One strike connected: take it off the number the hero is reading as, and flash
# the line so the drop is seen rather than just noticed later.
func _drop_shown_hp(amount: int) -> void:
	if _hp_shown < 0 or amount <= 0:
		return
	_hp_shown = maxi(0, _hp_shown - amount)
	_paint_hp()
	if _hero_hp == null:
		return
	var t := _hero_hp.create_tween()
	t.tween_property(_hero_hp, "modulate", Color(1.0, 0.45, 0.4), 0.08)
	t.tween_property(_hero_hp, "modulate", Color.WHITE, 0.3)

# The playback is over (or was cut short): the label goes back to the run's real
# Health, which by now includes anything that healed after the resolve — and the
# shield row with it, since a reported game takes every Temporary Shield with it
# whether or not anything broke one.
func _end_hp_playback() -> void:
	if _hp_shown < 0 and _shields_shown.x < 0 and _shields_shown.y < 0:
		return
	_hp_shown = -1
	_shields_shown = Vector2i(-1, -1)
	_paint_hp()
	_fill_shields()

# ONE SHIELD BREAKS, in time with the blow that broke it. Called from the strike
# beat for every attack the loop marked `blocked`, which is one whole hit stopped
# dead (§3) — so it is one shield, whatever the damage was.
#
# The TEMPORARY pool goes first, which is also the far end of the row (§4.3), so
# "take the last one" is the whole of the ordering. The sprite is not merely
# removed: it flares white, swells and fades where it stood, because a shield
# quietly ceasing to be drawn is indistinguishable from a repaint.
const SHIELD_BREAK_TIME: float = 0.34

# The shields still standing over the hero: the row's sprites, minus any that is
# mid-break. The count the player is reading, in other words — a shield fading out
# of the row is one they no longer have.
func standing_shields() -> Array:
	var out: Array = []
	if _hero_shields == null:
		return out
	for child in _hero_shields.get_children():
		if not child.has_meta(&"breaking") and not child.has_meta(&"shield_count"):
			out.append(child)
	return out

func _break_one_shield() -> void:
	if _hero_shields == null or _hero_shields.get_child_count() == 0:
		return
	var was_counted: bool = _shields_shown.x + _shields_shown.y > SHIELD_PIPS_MAX
	if _shields_shown.x > 0:
		_shields_shown.x -= 1
	elif _shields_shown.y > 0:
		_shields_shown.y -= 1
	else:
		return
	if was_counted:
		# A COUNTED ROW LOSES A NUMBER, not a sprite: the count goes down by one
		# and the row flinches, as the pip row did when it was a single label.
		_fill_shields()
		_pop_shield_pips()
		return
	# The row about to lose a sprite no longer matches what it was built from.
	_shields_drawn = ""
	var node: Control = _hero_shields.get_child(_hero_shields.get_child_count() - 1)
	if node == null or not is_instance_valid(node):
		return
	# ANIMATED WHERE IT STANDS, still inside the row. Re-parenting it onto the FX
	# layer would let the survivors close up immediately, but the position it would
	# have to be dropped at is the one the container has not worked out yet: a
	# resolve rebuilds this row and breaks its first shield in the SAME frame, and
	# a child sorted no later than the end of that frame still reads as (0, 0). A
	# scale is a draw transform and moves nobody, so the row simply holds its shape
	# for the third of a second the break takes and closes up when the node goes.
	node.pivot_offset = node.size * 0.5
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Marked, so "how much armour is standing" can be answered while one is still
	# on its way out (standing_shields).
	node.set_meta(&"breaking", true)
	var t := node.create_tween()
	t.set_parallel(true)
	t.tween_property(node, "scale", Vector2(1.7, 1.7), SHIELD_BREAK_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(node, "modulate", Color(1, 1, 1, 0), SHIELD_BREAK_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	t.set_parallel(false)
	t.tween_callback(node.queue_free)

func clear_fx() -> void:
	# A playback cut short must not leave a body invisible behind a ghost that
	# will never land, so the reveal happens here too.
	_reveal_hidden()
	_end_hp_playback()
	if _fx_layer == null:
		return
	for c in _fx_layer.get_children():
		c.queue_free()

# Show every body a ghost was standing in for. Idempotent, and safe against the
# nodes having been rebuilt by a repaint mid-playback.
func _reveal_hidden() -> void:
	_free_slide_ghosts()
	for part in _hidden_parts:
		if is_instance_valid(part):
			part.modulate.a = 1.0
	_hidden_parts.clear()

# Play back the resolve the player just triggered: the front line strikes (each
# attacker flashes and throws its damage number at the hero, who recoils), then
# the whole field slides one column closer — including the game you just reported,
# which walks in from off-field onto the spawn column.
#
# The hero's Health comes down WITH it: `hp_before` is what the run had before
# the report, and each strike takes its own bite out of that number as it lands
# (see _drop_shown_hp). Pass -1 and it's reconstructed by adding the resolve's
# damage back onto the current Health — near enough for a caller that didn't
# snapshot, exact for one that did.
#
# Returns HOW LONG the playback runs, in seconds (0.0 when there was nothing to
# show). The end-of-run screen waits that long before landing — a killing blow
# the verdict wipes off mid-flight may as well not exist.
func animate_resolve(before: Dictionary, res: Dictionary, hp_before: int = -1,
		shields_before: Vector2i = Vector2i(-1, -1)) -> float:
	if _fx_layer == null or not is_inside_tree():
		return 0.0
	clear_fx()
	_fx_gen += 1
	# The pictures the BEFORE capture took, read before the after capture below
	# replaces them: a body gone from the stack has no other copy of its art.
	var before_art: Dictionary = _captured_art.duplicate()
	var after: Dictionary = capture_positions()
	_hp_shown = hp_before if hp_before >= 0 else GameState.hp + _health_damage_in(res)
	_paint_hp()
	# `shields_before` is (temporary, permanent) as they stood before the resolve —
	# NOT reconstructable from what is left, the way Health is: reporting a game
	# expires every Temporary Shield whether or not a blow touched it, so adding
	# the blocked hits back onto the current pools would draw armour that was
	# already spent. A caller that didn't snapshot simply gets the old behaviour
	# (the row is the run's, and it has already moved on).
	_shields_shown = shields_before
	if _shields_shown.x >= 0 or _shields_shown.y >= 0:
		_fill_shields()

	# One playback per TURN (§7.4). Each turn is the same beat the board has
	# always played — the front line strikes, then the field closes up — and the
	# whole point of the mechanic is that near the Amulet you watch that beat land
	# twice over for having handed a game in at all. Collapsing it into a single
	# slide would hide exactly the thing the player needs to feel.
	var frames: Array = _turn_rect_frames(before, after, res)
	var turns: int = maxi(1, frames.size() - 1)
	# Whether the resolve ended on a hunt (§7.6) — the turn Predatory Scent buys is
	# the only one a report ever plays, so it is the last one when there is one.
	var hunted: bool = not (res.get("predators", []) as Array).is_empty()
	var elapsed: float = _play_departures(before, after, before_art)
	# When the last damage number thrown by any turn finally finishes fading. It
	# outlives the strike beat the schedule counts (see FX_NUMBER_TAIL), and on the
	# blow that ends a run there is no slide afterwards to cover for that.
	var numbers_end: float = 0.0
	for turn in range(turns):
		var from_frame: Dictionary = frames[turn]
		var to_frame: Dictionary = frames[turn + 1]
		# How long this turn's strikes run past a single beat: 0 for one attacker,
		# the stagger across them for several, -1 when nothing struck at all.
		var spread: float = _play_turn_strikes(turn, from_frame, res, elapsed)
		var struck: bool = spread >= 0.0
		# The slide waits for its own turn's strike to land, and only for that:
		# a turn where nothing attacked starts moving immediately.
		var slide_at: float = elapsed + (FX_ATTACK_TIME + spread if struck else 0.0)
		if struck:
			numbers_end = maxf(numbers_end, slide_at + FX_NUMBER_TAIL)
		var slid: bool = _play_turn_slides(from_frame, to_frame, slide_at)
		# A turn nobody acted on costs no time — an empty board resolves as
		# instantly as it always did.
		if struck or slid:
			# The counter only earns its place when there is more than one turn to
			# count — or when the turn is PREDATORY SCENT'S (§7.6), which is not the
			# board's clock at all: a handful of bodies get a free swing for a status
			# goal the player left unmet, and the board names it rather than leaving
			# the player to wonder why anything moved after a game handed in.
			var hunt_turn: bool = hunted and turn == turns - 1
			if turns > 1 or hunt_turn:
				_spawn_turn_counter(turn + 1, turns, elapsed, hunt_turn)
			elapsed = slide_at + (FX_SLIDE_TIME if slid else 0.0)
	# The newcomers last, once the board has finished moving: they stand on the
	# ground the turns left, and walking them on through a slide would be two
	# things moving through each other.
	elapsed = _play_arrivals(before, after, elapsed)
	# …and any newcomer that found no room at all shoves its lane into the hero
	# (GameLoop2._crash_into_player, §7.3a), once the board has finished moving.
	var crash_end: float = play_crashes(GameLoop2.take_crashes(), after, elapsed)
	if crash_end > elapsed:
		numbers_end = maxf(numbers_end, crash_end + FX_NUMBER_TAIL)
		elapsed = crash_end
	# Whatever the ghosts were standing in for comes back at the end of the whole
	# playback, not at the end of each turn: a body that moved on turn 1 and then
	# stood still has no turn-3 ghost to hand it back. The Health line stops being
	# the playback's and goes back to the run's at the same moment.
	var gen: int = _fx_gen
	if elapsed > 0.0:
		# Only for THIS playback: a newer one has already revealed this one's bodies
		# (clear_fx) and hidden its own, and must not have them shown under it.
		_after(elapsed, func():
			if gen == _fx_gen:
				_reveal_hidden()
				_end_hp_playback())
	else:
		_reveal_hidden()
		_end_hp_playback()
	# A board where nothing moved still resolves instantly — there was never
	# anything to watch, so there is nothing to hold open. Otherwise the answer is
	# the last thing that is actually still on screen, plus the breath to land on.
	if elapsed <= 0.0 and numbers_end <= 0.0:
		return 0.0
	return maxf(elapsed, numbers_end) + FX_END_BREATH

# How much HEALTH a resolve cost, as opposed to how much damage was thrown at it:
# shields eat the difference, and a hit a shield swallowed moves no Health.
func _health_damage_in(res: Dictionary) -> int:
	var total: int = 0
	for a in res.get("attacks", []):
		if a is Dictionary and a.has("damage"):
			total += maxi(0, int(a["damage"]) - int(a.get("blocked", 0)))
	return total

# The board's geometry at the start of each turn, as instance -> global Rect2.
# frames[0] is where everyone stood before the resolve and frames[n] where they
# ended up; the ones between are rebuilt from the grid coordinates the loop
# snapshotted per turn (res.turn_frames), because those positions were never
# drawn and so cannot be captured from live nodes.
func _turn_rect_frames(before: Dictionary, after: Dictionary, res: Dictionary) -> Array:
	var snapshots: Array = res.get("turn_frames", [])
	var frames: Array = [before]
	for i in range(snapshots.size()):
		# The last snapshot IS the board as drawn, so use the real rects for it —
		# they carry the off-field lane's layout, which grid maths can't derive.
		if i == snapshots.size() - 1:
			frames.append(after)
			continue
		var frame: Dictionary = {}
		var snap: Dictionary = snapshots[i]
		for inst in snap.keys():
			var rect: Variant = _grid_rect_for(int(inst), snap[inst])
			# No rect (off-grid, or an enemy that has since left the board): hold it
			# wherever it was last seen so it doesn't teleport to the origin.
			frame[int(inst)] = rect if rect != null else (
				after.get(int(inst)) if after.has(int(inst)) else before.get(int(inst)))
		frames.append(frame)
	if frames.size() == 1:
		frames.append(after)
	return frames

# The global Rect2 an enemy's footprint would occupy standing at `at` =
# Vector2i(col, row). Null when that isn't a spot on the board (the off-grid
# queue), since the overflow lane is laid out by a container, not by grid maths.
func _grid_rect_for(instance: int, at: Vector2i):
	if _field == null or at.x > GameLoop2.grid_cols():
		return null
	var entry: Dictionary = _stack_entry(instance)
	var e: GoalEnemyData = entry.get("enemy") if not entry.is_empty() else null
	if e == null:
		return null
	return Rect2(_local_rect(_field).position + _cell_pos(at.y, at.x),
		_span_size(e.footprint_rows(), e.footprint_cols()))

# Play the strikes belonging to one turn, from the positions the attackers held
# when they threw them. Returns whether anything actually connected.
func _play_turn_strikes(turn: int, frame: Dictionary, res: Dictionary,
		delay: float) -> float:
	var hero_rect: Rect2 = _local_rect(_hero_icon)
	var struck: bool = false
	# This turn's blows first, so the stagger can be sized to how many there are.
	var blows: Array = []
	for a in res.get("attacks", []):
		if not (a is Dictionary) or not a.has("damage"):
			continue
		# Attacks logged before the turn field existed (a restored save, a test
		# building a result by hand) all belong to the first turn.
		if int(a.get("turn", 0)) != turn:
			continue
		if not frame.has(int(a.get("instance", 0))):
			continue
		blows.append(a)
	# ONE AFTER ANOTHER. Five bodies striking on one frame threw five numbers onto
	# one spot over the hero and read as a single smear; staggered, each blow is
	# its own flash and its own number, and the Health line counts down with them.
	var step: float = stagger_step(blows.size())
	var base_delay: float = delay
	for i in range(blows.size()):
		var a: Dictionary = blows[i]
		var inst: int = int(a.get("instance", 0))
		delay = base_delay + step * i
		struck = true
		var from: Rect2 = frame[inst]
		# What this one blow actually cost in Health — the rest of it was eaten by a
		# shield, and the hero's number shouldn't move for the part that was.
		var to_health: int = maxi(0, int(a["damage"]) - int(a.get("blocked", 0)))
		# A blocked blow is a shield gone, and it goes HERE — on the frame the strike
		# lands, beside the damage number, rather than silently before the playback
		# started.
		var blocked: bool = int(a.get("blocked", 0)) > 0
		var gen: int = _fx_gen
		_after(delay, func():
			_spawn_strike_flash(from)
			# A BLOCKED BLOW IS THROWN AS A SHIELD HIT, not as Health: blue, and
			# saying so. A red "-3" flying in while the Health line held still read as
			# the number lying (owner, 5 Nov 2026: damage has to "flow properly with
			# the shields being lost").
			_spawn_damage_number(int(a["damage"]), from, hero_rect, blocked))
		# …and what it COSTS lands when the number does, not when it was thrown:
		# the shield breaks or the Health drops on impact, one blow at a time, so the
		# row and the number go down in the same order the blows arrive.
		_after(delay + FX_IMPACT_TIME, func():
			if gen != _fx_gen:
				return
			if blocked:
				_break_one_shield()
			else:
				_drop_shown_hp(to_health)
			_punch_hero())
	if not struck:
		return -1.0
	return step * (blows.size() - 1)

# Slide every body whose square changed over one turn, starting `delay` seconds
# into the playback.
func _play_turn_slides(from_frame: Dictionary, to_frame: Dictionary, delay: float) -> bool:
	var slid: bool = false
	for inst in to_frame.keys():
		if not from_frame.has(inst):
			continue
		var from_rect: Rect2 = from_frame[inst]
		var to_rect: Rect2 = to_frame[inst]
		if from_rect.position.distance_to(to_rect.position) < 2.0:
			continue
		slid = true
		_spawn_slide_ghost(int(inst), from_rect, to_rect, delay)
	return slid

# Run `fn` after `delay` seconds of the playback (immediately at delay 0). One
# helper so every phase of a multi-turn resolve is scheduled the same way.
func _after(delay: float, fn: Callable) -> void:
	if delay <= 0.0:
		fn.call()
		return
	var t := create_tween()
	t.tween_interval(delay)
	t.tween_callback(fn)

# "TURN 1 / 2" over the board as each turn opens — the count is the mechanic, so
# it is spelled out rather than left to be inferred from how many times the hero
# flinched. A Predatory Scent turn names itself instead: it is a body's own extra
# turn, and a player watching the board move after handing a game in is owed the
# reason why.
func _spawn_turn_counter(turn: int, turns: int, delay: float,
		hunt: bool = false) -> void:
	if _field == null:
		return
	var band: Color = HUNT_BAND if hunt else UITheme.ACCENT
	var rect: Rect2 = _local_rect(_field)
	_after(delay, func():
		var lbl := Label.new()
		lbl.text = ("⚠ PREDATORY SCENT" if hunt
			else "TURN %d / %d" % [turn, turns])
		lbl.add_theme_font_size_override("font_size", UITheme.FONT_HERO)
		lbl.add_theme_color_override("font_color", band)
		lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		lbl.add_theme_constant_override("outline_size", 7)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fx_layer.add_child(lbl)
		# Inside the board's top edge, not above it: the strip and the verb toolbar
		# live up there, and a counter drawn over them reads as part of the chrome
		# instead of as something happening on the field.
		lbl.position = rect.position + Vector2(rect.size.x * 0.5 - 60, 30)
		var t := lbl.create_tween()
		t.set_parallel(true)
		t.tween_property(lbl, "position", lbl.position - Vector2(0, 22), 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.tween_property(lbl, "modulate:a", 0.0, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		t.set_parallel(false)
		t.tween_callback(lbl.queue_free))

# A logged attempt, played on the hero (§3): a lost run pops one shield pip off
# and floats what it cost. `cost` is "shield" or "bonus" while either pool lasts —
# both are a pip, since both are shields.
#
# "turn" plays NOTHING here. Once the pools are gone a lost run hands the board a
# turn instead, and that turn is shown the way every other turn in the game is:
# the host replays it with animate_resolve, which throws the real damage numbers
# from the bodies that threw them and recoils the hero for what actually landed.
# A "-1 ♥" floated from here on top of that would be a second, invented number.
func play_attempt_fx(cost: String) -> void:
	if _fx_layer == null or not is_inside_tree():
		return
	if cost == "shield" or cost == "bonus":
		_float_over_hero("-1 🛡", SHIELD_BLUE)
		_pop_shield_pips()

# A number rising off the hero — the attempt tracker's feedback, thrown from the
# portrait rather than from an enemy since the player is the one spending here.
func _float_over_hero(text: String, color: Color) -> void:
	if _hero_icon == null:
		return
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", UITheme.FONT_TITLE_LG)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	lbl.add_theme_constant_override("outline_size", 6)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(lbl)
	var from: Rect2 = _local_rect(_hero_icon)
	lbl.position = from.position + Vector2(from.size.x * 0.3, 0)
	var t := lbl.create_tween()
	t.set_parallel(true)
	t.tween_property(lbl, "position", lbl.position - Vector2(0, 46), 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(lbl, "modulate:a", 0.0, 0.7).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	t.set_parallel(false)
	t.tween_callback(lbl.queue_free)

# The pip row flinches as one goes out — the row is a single label, so it's the row
# that flashes and settles rather than an individual glyph.
func _pop_shield_pips() -> void:
	if _hero_shields == null:
		return
	_hero_shields.pivot_offset = _hero_shields.size * 0.5
	var t := _hero_shields.create_tween()
	t.tween_property(_hero_shields, "scale", Vector2(1.25, 1.25), 0.08).set_trans(Tween.TRANS_BACK)
	t.tween_property(_hero_shields, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var f := _hero_shields.create_tween()
	f.tween_property(_hero_shields, "modulate", Color(1, 1, 1, 0.35), 0.08)
	f.tween_property(_hero_shields, "modulate", Color.WHITE, 0.3)

# A white burst over an attacking enemy's cell.
func _spawn_strike_flash(rect: Rect2) -> void:
	var flash := ColorRect.new()
	flash.color = Color(1, 1, 1, 0.75)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.size = rect.size
	_fx_layer.add_child(flash)
	flash.position = rect.position
	var t := flash.create_tween()
	t.tween_property(flash, "modulate:a", 0.0, 0.42).set_trans(Tween.TRANS_SINE)
	t.tween_callback(flash.queue_free)

# A damage number thrown from the attacker toward the hero.
func _spawn_damage_number(amount: int, from: Rect2, hero: Rect2,
		blocked: bool = false) -> void:
	var lbl := Label.new()
	lbl.text = ("🛡 -%d" if blocked else "-%d") % amount
	lbl.add_theme_font_size_override("font_size", UITheme.FONT_DISPLAY)
	lbl.add_theme_color_override("font_color", SHIELD_BLUE if blocked else Color(1.0, 0.42, 0.38))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	lbl.add_theme_constant_override("outline_size", 6)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(lbl)
	lbl.position = from.position + Vector2(from.size.x * 0.25, 0)
	var target: Vector2 = hero.position + Vector2(hero.size.x * 0.25, -18)
	var t := lbl.create_tween()
	t.set_parallel(true)
	t.tween_property(lbl, "position", target, FX_ATTACK_TIME * 0.85).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(lbl, "modulate:a", 0.0, FX_ATTACK_TIME * 0.85).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	t.set_parallel(false)
	t.tween_callback(lbl.queue_free)

# The hero recoils when the front line connects.
func _punch_hero() -> void:
	if _hero_icon == null:
		return
	_hero_icon.pivot_offset = _hero_icon.size * 0.5
	# One recoil at a time: staggered blows land closer together than a recoil
	# lasts, and two tweens driving the same scale fight each other into a judder.
	for old in _punch_tweens:
		if old != null and old.is_valid():
			old.kill()
	_punch_tweens.clear()
	var t := _hero_icon.create_tween()
	t.tween_property(_hero_icon, "scale", Vector2(1.14, 0.9), 0.09).set_trans(Tween.TRANS_BACK)
	t.tween_property(_hero_icon, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var f := _hero_icon.create_tween()
	f.tween_property(_hero_icon, "modulate", Color(1.0, 0.55, 0.55), 0.09)
	f.tween_property(_hero_icon, "modulate", Color.WHITE, 0.34)
	_punch_tweens = [t, f]

# THE SHOVE THAT HITS YOU, played (§7.3a): a newcomer with no room leaned on a
# lane packed to the front. The push runs through the lane from the back — each
# body jolts toward the hero a beat after the one behind it — and when it reaches
# the front line the body shoved into the hero lands its hit, the
# way a turn's strikes do. Nothing actually moves: the bodies settle back where
# they stood, which is what they did.
#
# `crashes` is GameLoop2.take_crashes(); `rects` the board's positions
# (capture_positions). Starts at `delay`; returns when the last hit has landed
# (`delay` itself when there was nothing to play).
const FX_CRASH_JOLT: float = 0.22     # one body's lurch forward (and as long back)
const FX_CRASH_WAVE: float = 0.08     # the push reaching the next body down the lane

func play_crashes(crashes: Array, rects: Dictionary = {}, delay: float = 0.0) -> float:
	if crashes.is_empty() or _fx_layer == null or not is_inside_tree():
		return delay
	if rects.is_empty():
		rects = capture_positions()
	var hero_rect: Rect2 = _local_rect(_hero_icon) if _hero_icon != null else Rect2()
	var at: float = delay
	for crash in crashes:
		if not (crash is Dictionary):
			continue
		var hits: Array = crash.get("hits", [])
		# The newcomer leans first, from wherever it is waiting.
		# Every body the push runs through, back to front (the record's `chain`);
		# only the front one(s) in `hits` swing.
		var wave: Array = [int(crash.get("instance", 0))]
		for b in crash.get("chain", hits.map(func(h): return int((h as Dictionary).get("instance", 0)))):
			wave.append(int(b))
		var k: int = 0
		for inst in wave:
			if not rects.has(inst):
				continue
			_jolt(inst, rects[inst], hero_rect, at + FX_CRASH_WAVE * k)
			k += 1
		var land: float = at + FX_CRASH_WAVE * maxi(k - 1, 0) + FX_CRASH_JOLT
		var step: float = stagger_step(hits.size())
		var gen: int = _fx_gen
		for i in range(hits.size()):
			var h: Dictionary = hits[i]
			var inst: int = int(h.get("instance", 0))
			if bool(h.get("stunned", false)) or not rects.has(inst):
				continue
			var from: Rect2 = rects[inst]
			var dmg: int = int(h.get("damage", 0))
			var to_health: int = maxi(0, dmg - int(h.get("blocked", 0)))
			var blocked: bool = int(h.get("blocked", 0)) > 0
			_after(land + step * i, func():
				_spawn_strike_flash(from)
				if dmg > 0:
					_spawn_damage_number(dmg, from, hero_rect, blocked))
			# The cost lands with the number, as a turn's blows do (_play_turn_strikes).
			_after(land + step * i + FX_IMPACT_TIME, func():
				if gen != _fx_gen:
					return
				if blocked:
					_break_one_shield()
				else:
					_drop_shown_hp(to_health)
				if dmg > 0:
					_punch_hero())
		at = land + step * maxi(hits.size() - 1, 0) + maxf(FX_CRASH_JOLT, FX_IMPACT_TIME)
	return at

# One body lurching a third of its width toward the hero and back, drawn by a
# ghost while the real one is hidden.
func _jolt(inst: int, rect: Rect2, hero: Rect2, delay: float) -> void:
	var entry: Dictionary = _stack_entry(inst)
	var art: Texture2D = GameLoop2.entry_image(entry) if not entry.is_empty() else null
	if art == null:
		return
	var parts: Array = []
	for part in [_holder_for_instance(inst), _badges_for_instance(inst)]:
		if part != null:
			parts.append(part)
	var ghost := _ghost_for(art, rect)
	ghost.modulate.a = 0.0
	var toward: Vector2 = Vector2(-1, 0)
	if hero.size.x > 0.0:
		toward = (hero.get_center() - rect.get_center()).normalized()
	var lunge: Vector2 = rect.position + toward * rect.size.x * 0.33
	var gen: int = _fx_gen
	var t := ghost.create_tween()
	t.tween_interval(delay)
	t.tween_callback(func():
		ghost.modulate.a = 1.0
		for part in parts:
			if is_instance_valid(part):
				part.modulate.a = 0.0)
	t.tween_property(ghost, "position", lunge, FX_CRASH_JOLT).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(ghost, "position", rect.position, FX_CRASH_JOLT).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_callback(func():
		ghost.queue_free()
		if gen != _fx_gen:
			return
		for part in parts:
			if is_instance_valid(part):
				part.modulate.a = 1.0)

# A crash that happened OUTSIDE a resolve (arriving at a game, a spawner's brood
# finding no room): played on its own, over the board as it stands. The Health
# and shield row are wound back by what the crash took so they come down WITH the
# hits rather than having already dropped before the push was drawn.
func _play_loose_crashes() -> void:
	if not GameLoop2.has_crashes() or _fx_layer == null or not is_inside_tree():
		return
	var crashes: Array = GameLoop2.take_crashes()
	var lost: int = 0
	var broke_temp: int = 0
	var broke_bonus: int = 0
	for crash in crashes:
		for h in (crash as Dictionary).get("hits", []):
			lost += maxi(0, int(h.get("damage", 0)) - int(h.get("blocked", 0)))
			if int(h.get("blocked", 0)) > 0:
				# Wound back into the pool it actually came out of — the temporary row
				# first (§4.3), and a Shield that stays only once those were gone.
				if String(h.get("pool", "temp")) == "bonus":
					broke_bonus += 1
				else:
					broke_temp += 1
	_fx_gen += 1
	_hp_shown = GameState.hp + lost
	_shields_shown = Vector2i(GameState.shields + broke_temp,
		GameState.bonus_shields + broke_bonus)
	_paint_hp()
	_fill_shields()
	var end: float = play_crashes(crashes)
	var gen: int = _fx_gen
	_after(end + FX_NUMBER_TAIL, func():
		if gen == _fx_gen:
			_end_hp_playback())

# Bodies that were on the board when the resolve began and are not on it now —
# cleared at the hand-in, bombed, carried off — fade and shrink where they stood.
# Returns when the last of them has gone (0 when none did), which is when the
# rest of the playback starts.
func _play_departures(before: Dictionary, after: Dictionary, art: Dictionary) -> float:
	var gone: Array = []
	for inst in before.keys():
		if not after.has(inst):
			gone.append(int(inst))
	if gone.is_empty():
		return 0.0
	var step: float = stagger_step(gone.size())
	for i in range(gone.size()):
		var inst: int = gone[i]
		var rect: Rect2 = before[inst]
		var ghost := _ghost_for(art.get(inst), rect)
		var t := ghost.create_tween()
		t.tween_interval(step * i)
		t.tween_callback(func(): ghost.pivot_offset = ghost.size * 0.5)
		t.set_parallel(true)
		t.tween_property(ghost, "scale", Vector2(0.6, 0.6), FX_DEPART_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		t.tween_property(ghost, "modulate", Color(1.0, 0.85, 0.5, 0.0), FX_DEPART_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		t.chain().tween_callback(ghost.queue_free)
	return step * (gone.size() - 1) + FX_DEPART_TIME

# Bodies that are on the board now and were not when the resolve began — the end
# of the game's spawns, a boss closing the band, a spawner's brood — walk on from
# just past the back edge to where they stand, one after another, with a flash
# where each lands. The real body stays hidden until its own ghost arrives, so it
# is never drawn twice. Starts at `delay`; returns when the last one has landed.
func _play_arrivals(before: Dictionary, after: Dictionary, delay: float) -> float:
	var came: Array = []
	for inst in after.keys():
		if not before.has(inst):
			came.append(int(inst))
	if came.is_empty():
		return delay
	# Back of the board first, in lane order: the order they are read in.
	came.sort_custom(func(a, b):
		var ra: Rect2 = after[a]
		var rb: Rect2 = after[b]
		return ra.position.y < rb.position.y if absf(ra.position.x - rb.position.x) < 1.0 \
			else ra.position.x > rb.position.x)
	var step: float = stagger_step(came.size())
	var entry_x: float = _local_rect(_field).end.x if _field != null else 0.0
	for i in range(came.size()):
		var inst: int = came[i]
		var to_rect: Rect2 = after[inst]
		var parts: Array = []
		for part in [_holder_for_instance(inst), _badges_for_instance(inst)]:
			if part != null:
				part.modulate.a = 0.0
				parts.append(part)
				if not _hidden_parts.has(part):
					_hidden_parts.append(part)
		var entry: Dictionary = _stack_entry(inst)
		var art: Texture2D = GameLoop2.entry_image(entry) if not entry.is_empty() else null
		# From past whichever is further right: the board's back edge, or the
		# body's own square (the off-field lane stands beyond the board).
		var from_x: float = maxf(entry_x, to_rect.position.x) + to_rect.size.x * 0.6
		var ghost := _ghost_for(art, Rect2(Vector2(from_x, to_rect.position.y), to_rect.size))
		ghost.modulate.a = 0.0
		var at: float = delay + step * i
		var t := ghost.create_tween()
		t.tween_interval(at)
		t.set_parallel(true)
		t.tween_property(ghost, "position", to_rect.position, FX_ARRIVE_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		t.tween_property(ghost, "modulate:a", 1.0, FX_ARRIVE_TIME * 0.5)
		t.chain().tween_callback(func():
			ghost.queue_free()
			for part in parts:
				if is_instance_valid(part):
					part.modulate.a = 1.0
			_spawn_arrival_flash(to_rect))
	return delay + step * (came.size() - 1) + FX_ARRIVE_TIME

# A TextureRect on the FX layer drawing `art` over `rect`, for a body that is
# moving in a way its real node cannot.
func _ghost_for(art: Texture2D, rect: Rect2) -> TextureRect:
	var ghost := TextureRect.new()
	ghost.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ghost.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if art != null:
		ghost.texture = art
		ghost.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ghost.size = rect.size
	_fx_layer.add_child(ghost)
	ghost.position = rect.position
	return ghost

# The ring a newcomer lands in: a frame in the danger colour that swells and
# fades over the square, so "that one is new" survives a glance away.
func _spawn_arrival_flash(rect: Rect2) -> void:
	if _fx_layer == null:
		return
	var ring := Panel.new()
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Color(UITheme.DANGER.r, UITheme.DANGER.g, UITheme.DANGER.b, 0.18)
	box.border_color = UITheme.DANGER
	box.set_border_width_all(3)
	box.set_corner_radius_all(6)
	ring.add_theme_stylebox_override("panel", box)
	_fx_layer.add_child(ring)
	ring.position = rect.position
	ring.size = rect.size
	ring.pivot_offset = rect.size * 0.5
	var t := ring.create_tween()
	t.set_parallel(true)
	t.tween_property(ring, "scale", Vector2(1.18, 1.18), 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(ring, "modulate:a", 0.0, 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(ring.queue_free)

# Slide a copy of an enemy from where it stood to where it now stands, hiding the
# real one until the whole playback is over (_reveal_hidden). `delay` is how far
# into the playback this slide begins.
#
# ONE GHOST PER BODY FOR THE WHOLE PLAYBACK, visible from the first frame. It used
# to be one ghost per turn, invisible until its own slide began and freed the
# moment it landed — while the real body was hidden from the very start. So a body
# that moved VANISHED for the whole strike beat before its slide, again between
# turns, and for every later turn it stood still in: enemies blinked out exactly
# when the player was watching them move. Now the ghost stands in the body's old
# square from frame one, each turn's slide is queued onto that same ghost, and it
# holds wherever it landed until the playback hands the board back.
# A PUSH, PLAYED (owner, 5 Nov 2026: "make sure there's time for the push
# animation"). The Push verb used to repaint the shoved body in its new square
# with nothing in between, so a body jumped. Now everything that moved between
# `before` (capture_positions, taken before the shove) and the board as it stands
# slides there, a little slower than a turn's advance because it is one deliberate
# move rather than the whole field closing up. Returns how long it runs.
const FX_PUSH_TIME: float = 0.42

func animate_push(before: Dictionary) -> float:
	if _fx_layer == null or not is_inside_tree() or before.is_empty():
		return 0.0
	clear_fx()
	_fx_gen += 1
	var after: Dictionary = capture_positions()
	var moved: bool = false
	for inst in after.keys():
		if not before.has(inst):
			continue
		var from_rect: Rect2 = before[inst]
		var to_rect: Rect2 = after[inst]
		if from_rect.position.distance_to(to_rect.position) < 2.0:
			continue
		moved = true
		_spawn_slide_ghost(int(inst), from_rect, to_rect, 0.0, FX_PUSH_TIME)
	if not moved:
		return 0.0
	var gen: int = _fx_gen
	_after(FX_PUSH_TIME + 0.05, func():
		if gen == _fx_gen:
			_reveal_hidden())
	return FX_PUSH_TIME

func _spawn_slide_ghost(instance: int, from_rect: Rect2, to_rect: Rect2,
		delay: float = 0.0, time: float = FX_SLIDE_TIME) -> void:
	var ghost: TextureRect = _slide_ghosts.get(instance)
	if ghost == null or not is_instance_valid(ghost):
		var entry: Dictionary = _stack_entry(instance)
		var e: GoalEnemyData = entry.get("enemy") if not entry.is_empty() else null
		ghost = TextureRect.new()
		ghost.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ghost.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var portrait: Texture2D = GameLoop2.entry_image(entry) if not entry.is_empty() else null
		if e != null and portrait != null:
			ghost.texture = portrait
			ghost.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ghost.size = from_rect.size
		_fx_layer.add_child(ghost)
		ghost.position = from_rect.position
		_slide_ghosts[instance] = ghost

		# Hide the settled body AND its badges while the ghost stands in for it, so
		# the enemy isn't drawn in two places at once. They come back, and the ghost
		# goes, when the playback ends (see animate_resolve). The WHOLE node on the
		# board, frames included — hiding only the art left its tinted squares
		# sitting at the destination before the ghost had set off.
		var whole: Variant = _enemy_nodes.get(instance)
		var body_part: Control = whole if whole != null and is_instance_valid(whole) \
			else _holder_for_instance(instance)
		for part in [body_part, _badges_for_instance(instance)]:
			if part != null:
				part.modulate.a = 0.0
				if not _hidden_parts.has(part):
					_hidden_parts.append(part)

	var t := ghost.create_tween()
	t.tween_interval(maxf(delay, 0.0))
	t.set_parallel(true)
	t.tween_property(ghost, "position", to_rect.position, time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	t.tween_property(ghost, "size", to_rect.size, time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

# Free every slide ghost — on the same frame the real bodies are revealed, so
# there is no frame with neither on screen.
func _free_slide_ghosts() -> void:
	for inst in _slide_ghosts:
		var g: Variant = _slide_ghosts[inst]
		if g != null and is_instance_valid(g):
			g.queue_free()
	_slide_ghosts.clear()

# The hero's frame: a HoverPanel whose hover is the CHARACTER's full card when
# the frame is drawing the character (a player with no art), and the player's
# card otherwise (_paint_hero_cards).
class HeroFrame extends HoverPanel:
	func _make_custom_tooltip(for_text: String) -> Object:
		if bool(get_meta(&"character_card", false)):
			return CharacterBadge.card(Data.get_character2(GameState.character_id))
		return HoverCard.tip(self, for_text)
