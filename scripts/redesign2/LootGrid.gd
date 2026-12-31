class_name LootGrid
extends Container

# The pack's loot, as a GRID YOU CAN REARRANGE (§4.3) — the fixed 3x3 and every
# bag attached to it (docs/loot-passives.md §6).
#
# The grid is always the CAPACITY, never the count: the empty slots are how the
# window says how much room is left, which is the fact the cap makes interesting,
# and three tiles in a 3x3 read as three of nine where three tiles in a row that
# wraps read as all there is.
#
# THREE SURFACES DRAW THIS SAME GRID, which is why it is a class rather than a
# method on one of them:
#
#   the LOOT WINDOW  — `allow_reorder`, `show_use`. Pieces can be dragged between
#                      slots, bags can be moved and turned, and each piece
#                      carries the button that spends it.
#   the DROP MODAL   — `allow_take`. The pack as it stands, with every slot a
#                      target for the piece the game just paid out — and the
#                      pack's edge a target for a bag it paid out.
#   the DRAG PACK    — `allow_floor_take`, for the length of a drag off the floor.
#
# WHAT AN ARRANGEMENT CAN BE: ANY OF THEM. A piece goes wherever it is dropped —
# onto another piece, which swaps the two, or onto any empty slot, which leaves a
# hole behind it. `GameState.loot_items` stays dense because indices are what
# `use_loot` is addressed by; the SLOT rides on the entry instead, and
# `GameState.loot_layout()` is the one place the two are put back together. The
# grid redraws from that afterwards — so where a piece lands is where the run says
# it is, never a position the view is remembering on its own.
#
# WHERE A SLOT IS DRAWN IS ASKED OF THE RUN TOO (GameState.pack_cell_of). The
# grid used to be a GridContainer three wide; a pack with bags on it is a shape,
# not a rectangle, so this is a Container that places each slot on its own cell
# and shrinks every cell alike when the shape outgrows the room it is given
# (`fit_scale`). THE CHILDREN ARE STILL THE SLOTS, IN SLOT ORDER — child `i` is
# slot `i`, which every caller and test relies on. The bag handles and the drop
# ghost are INTERNAL children, so they are not among them.
#
# TWO NUMBERS, AND THEY ARE NOT THE SAME NUMBER. Every signal below that names a
# piece hands over its INDEX in `GameState.loot_items` (what `use_loot`,
# `remove_loot_at` and the info card all take); `moved` alone deals in SLOTS,
# because moving is the one thing that is about where a piece is drawn.

# A piece was dropped into a slot from outside the pack (the drop modal's payload).
# `slot` is which one it was dropped on, and `offer` says WHICH of the offers on
# the table it was — a payout of four identical unidentified capsules cannot be
# told apart by its entry.
signal take_requested(entry: Dictionary, slot: int, offer: int)
# A carried piece moved between slots (swapping with whatever was there), landing
# with its top-left on `to`, turned `rot` (docs/loot-passives.md §2, §10).
signal moved(from: int, to: int, rot: int)
# The Use button on a carried piece.
signal use_requested(index: int)
# A carried piece was dragged onto the bin (LootTrash).
signal discard_requested(index: int)
# One of the pieces a drop modal is offering was dragged onto the bin — which is
# the same answer as "Leave it", said with the hands.
signal offer_discarded(offer: int)
# A piece was dragged in OFF THE BATTLEFIELD FLOOR (§8.2). `cell` is the square it
# was lying on, which the page needs to clear — and to put the displaced piece
# back on, when the slot it landed in already had one. Separate from
# `take_requested` for exactly that: a floor take is the only one with somewhere
# to put what it evicts, so it is the only one that can land on a full pack.
signal floor_take_requested(entry: Dictionary, slot: int, cell: Vector2i)
# …and the same piece dragged onto the bin instead. Its square is emptied and the
# piece is gone — unlike leaving it lying there, which keeps it for the haul.
signal floor_discarded(cell: Vector2i)
# A BAG off a modal's table was dropped on the pack's edge: attach it at `origin`,
# turned `rot` (docs/loot-passives.md §6). Already checked against
# GameState.can_place_bag; the host places it and crosses the offer off.
signal bag_take_requested(entry: Dictionary, origin: Vector2i, rot: int, offer: int)
# …and a bag dragged in off the FLOOR, with the square it was lying on.
signal floor_bag_take_requested(entry: Dictionary, origin: Vector2i, rot: int, cell: Vector2i)
# An attached bag was dragged onto the bin. Only ever emitted for a bag that can
# come off (empty, holding up nothing); the host asks first and removes it.
signal bag_discard_requested(bag: int)
# An attached bag was moved or turned. The grid has already done it (moving a bag
# changes nothing but the drawing, so there is nothing for a host to decide) and
# rebuilt itself; this is for a host that draws something else off the pack.
signal bag_moved(bag: int)

const ACCENT := Color(0.72, 0.62, 0.86)
# The leather every bag is drawn on — the 3x3 wears the pack's own accent, so the
# part that is fixed and the parts that move read as two different things.
const BAG_TINT := Color(0.66, 0.48, 0.30)
# The width of the 3x3, which is still the width the pack starts at. Kept for the
# surfaces that size a column to "a pack's worth" of cells (DragPackPanel,
# LootUseModal) — with no bags on, that is still exactly right.
const COLS := 3
# The z the piece in your hand is drawn at — see `preview_cell`. Well clear of
# anything the page sets on itself, and under the 4096 ceiling Godot allows.
const DRAG_Z := 500
# The gutter between two cells. The GridContainer this used to be was set to the
# same step, so a pack with no bags on it draws to the pixel as it did.
const GAP := UITheme.GAP_SNUG
# How far the cells may shrink to fit a big pack. Below this the names under the
# art stop being readable, and the window grows instead.
const MIN_SCALE := 0.5
# Which way a turned copier points, in ASCII (a new glyph would need a font rebuild),
# and the same in words.
const ARROWS := {"right": ">", "down": "v", "left": "<", "up": "^"}
const WHERE := {"right": "to its right", "down": "below it", "left": "to its left",
	"up": "above it"}
# The handle a bag is dragged by, at full scale.
const HANDLE := 20

# Pieces already in the pack can be dragged between slots, and bags moved.
var allow_reorder: bool = false
# Slots accept a piece from OUTSIDE the pack (a drop modal's offer).
var allow_take: bool = false
# Slots accept a piece dragged in OFF THE BOARD (§8.2, `FloorLoot`). Its own flag
# rather than `allow_take`'s, because the two takes obey different rules about a
# full pack — see `can_accept`.
var allow_floor_take: bool = false
# Each filled cell carries the button that spends it.
var show_use: bool = false
# The bin will take a piece from this grid (LootTrash).
var allow_discard: bool = false
# A PICK UNDER WAY (OwnedPick.gd), or null. While it is set the pack is the answer
# to "which of your pieces": the ones it can take are ringed in its colour, the rest
# are dimmed, a click on a candidate chooses it, and nothing can be dragged.
var pick = null
# MOVING is off while a game is mid-report — the report step is between "played
# the game" and "said what happened", and the pack cannot be rearranged, taken from
# or binned in that gap.
#
# SPENDING is not, and that is the narrower rule this used to get wrong (§4.3). A
# piece of loot is spent for what it does to the run, and mid-game is exactly when
# the player knows what they want: a Scare Monster on the body walking toward them,
# a Fire on the front column, a capsule they are willing to gamble on. Being told
# to finish their paperwork first is the run refusing the thing it wants them to
# risk. A piece whose effect cannot land in that gap FIZZLES instead of being
# refused — Teleportation and Telepills do not move a run halfway through a game
# (Overworld2.loot_teleport). A FIZZLE TEACHES NOTHING, though: a piece is
# identified by using it only when the use actually landed, so a piece spent into
# a gap where its effect had nowhere to go is still an unknown piece.
var locked: bool = false
# The box the pack is shrunk to fit, at full scale. Wide and tall enough that the
# 3x3 alone is never shrunk — every surface was fitted to it at full size — and a
# bag or two beside it costs a little size rather than a relayout of the page.
var max_fit: Vector2 = Vector2.ZERO
# …or the width the HOST has for it, in place of the default four cells (the haul
# screen): wider when its left column is mostly air, NARROWER when the window is.
# A pack with bags beside it is wide rather than tall, so width is what decides
# how far it shrinks. It used to only ever widen the box, and on a 1280 window the
# haul has less than four cells' room beside its table: a four-bag pack stood
# 52px wider than it was given and took the frame off the window (test bot,
# 10 Dec 2026). 0 keeps the default.
var fit_width: float = 0.0

# The scale every cell is drawn at right now, and the cell drawn in the top-left.
var _scale: float = 1.0

# Every grid in the tree, so the thing in your hand can ask which pack it is over.
static var _live: Array = []

# THE SIZE A CELL IS DRAWN AT UNDER `at` (global), counting both this grid's own
# fit and whatever scales the page around it — or -1 when no pack is there. The
# piece in your hand asks every frame, so it is always the size of the slot it is
# about to land in: a shrunk pack of three bags draws its cells at 0.7, and a
# full-size cell hovering over it read as not fitting (docs/loot-passives.md §2).
# Latest first, so a pack that arrives mid-drag (DragPackPanel) wins over the page.
static func scale_under(at: Vector2) -> float:
	for i in range(_live.size() - 1, -1, -1):
		var g = _live[i]
		if not is_instance_valid(g) or not (g as LootGrid).is_visible_in_tree():
			continue
		if (g as LootGrid).get_global_rect().has_point(at):
			return (g as LootGrid)._scale * (g as LootGrid).get_global_transform().get_scale().x
	return -1.0

# How big `node`'s own drawing is on screen, for a preview to fall back to.
static func global_scale_of(node: CanvasItem) -> float:
	return node.get_global_transform().get_scale().x if node != null and node.is_inside_tree() else 1.0

# Scale the preview `holder` to `k` on screen (its parent may be scaled itself).
static func _fit_preview(holder: Control, k: float) -> void:
	var parent := holder.get_parent() as CanvasItem
	var outer: float = global_scale_of(parent) if parent != null else 1.0
	var want: float = k / maxf(outer, 0.01)
	if not is_equal_approx(holder.scale.x, want):
		holder.scale = Vector2(want, want)
var _top_left: Vector2i = Vector2i.ZERO
# A ring of empty cells around the pack, one deep, drawn while a BAG is in the
# air over a grid that would take it: the pack's edge is where a bag goes, so the
# grid has to reach past it for there to be anything to drop on.
var _ring: bool = false
# Where the bag in the air would land: {cells: Array, ok: bool, origin, rot}, or {}.
var _ghost: Dictionary = {}
var _overlay: Control = null
var _handles: Array = []
var _arts: Array = []
# The slot under the pointer for the drop being asked about — set by LootSlot for
# the length of one `can_accept` / `accept`, because a piece covering two cells is
# ONE drop target and the cell under the pointer is what the drop means. -1 means
# "the slot the question was asked of", which is what a direct call gets.
var drop_slot: int = -1

func _init() -> void:
	# Every pack on screen, for a button outside one (the relic strip's Use) to
	# light its targets in (UseTargets.show).
	add_to_group(GROUP)
	# The gutters are part of the drop target: a bag goes on the pack's EDGE, which
	# is exactly where there is no slot to catch it.
	mouse_filter = Control.MOUSE_FILTER_PASS
	_overlay = Control.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_ghost)
	add_child(_overlay, false, Node.INTERNAL_MODE_BACK)

# The width of the 3x3, still asked by name by older callers.
func grid_columns() -> int:
	return GameState.pack_bounds().size.x

# Draw the pack. Called on every change rather than patched in place: the pack is
# a few dozen cells at most and rebuilding it is cheaper than keeping a view in
# sync with an array that four systems can write to.
func rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	for h in _handles + _arts:
		if is_instance_valid(h):
			remove_child(h)
			h.queue_free()
	_handles.clear()
	_arts.clear()
	# Each bag's picture, UNDER the slots (INTERNAL_MODE_FRONT draws before the
	# ordinary children) — see `_draw` for why it is a node of its own.
	for i in range(GameState.pack_bags.size()):
		var art := BagArt.new()
		art.bag = i
		_arts.append(art)
		add_child(art, false, Node.INTERNAL_MODE_FRONT)
	# THE EMPTY SLOTS ARE PART OF THE DRAWING: "the grid is always the cap" is what
	# makes the room left readable, so this is the capacity and never the count.
	var layout: Array = GameState.loot_layout()
	for slot in range(GameState.loot_capacity()):
		var index: int = int(layout[slot])
		var entry = GameState.loot_items[index] if index >= 0 else null
		# A PIECE COVERING SEVERAL CELLS IS DRAWN ONCE, by the slot at its anchor,
		# stretched over its footprint (`_place`). Its other cells are still children
		# — child `i` is slot `i` — but hidden, and filled, so every question asked
		# of them ("is this taken?") gets the right answer.
		if index >= 0 and layout.find(index) != slot:
			add_child(_covered(slot, index, entry if entry is Dictionary else {}))
			continue
		add_child(_slot(slot, index, entry if entry is Dictionary else {}))
	# A HANDLE ON EVERY BAG, where the pack can be rearranged. An empty cell of a
	# bag drags the bag too, but a full bag has none, and a bag you cannot pick up
	# is not one you can move.
	if allow_reorder:
		for i in range(GameState.pack_bags.size()):
			var h := BagHandle.new()
			h.grid = self
			h.bag = i
			HoverCard.attach(h, bag_hover(i, "▸ Drag to move the bag and its contents. R or "
				+ "right-click turns it. Drop an empty bag on the bin to remove it."))
			_handles.append(h)
			add_child(h, false, Node.INTERNAL_MODE_BACK)
	_ring = _wants_ring(_drag_data())
	_relayout()

# A loose piece, drawn as a cell but belonging to no slot — the thing a drop modal
# offers up to be dragged in. Public because the modal builds it beside the grid
# rather than inside it.
static func loose_piece(entry: Dictionary, draggable: bool, host: LootGrid,
		with_name: bool = true, offer_index: int = -1,
		use_cb: Callable = Callable()) -> LootSlot:
	var slot := LootSlot.new()
	slot.grid = host
	slot.slot_index = -1
	slot.offer_index = offer_index
	slot.entry = entry
	slot.custom_minimum_size = Vector2(LootSlot.CELL, LootSlot.CELL)
	slot.add_theme_stylebox_override("panel", _filled_box(entry, true))
	slot.mouse_default_cursor_shape = Control.CURSOR_DRAG if draggable \
		else Control.CURSOR_ARROW
	HoverCard.attach(slot, LootSystem.hover_card(entry))
	slot.add_child(_cell_body(entry, use_cb, false, with_name))
	add_direction_arrow(slot, entry)
	return slot

# ---------------------------------------------------------------------------
# Layout: cells on their own coordinates, shrunk alike to fit
# ---------------------------------------------------------------------------

# One cell's size at full scale — every cell stands the same, full or empty (see
# LootSlot.cell_height), so the first slot answers for all of them.
func cell_size() -> Vector2:
	for c in get_children():
		if c is Control:
			var m: Vector2 = (c as Control).get_combined_minimum_size()
			return Vector2(maxf(m.x, LootSlot.CELL_W), m.y)
	return Vector2(LootSlot.CELL, LootSlot.CELL)

func _pitch() -> Vector2:
	return cell_size() + Vector2(GAP, GAP)

# The cells drawn: the pack's bounds, and the ring around them while a bag is in
# the air.
func _span() -> Rect2i:
	var r: Rect2i = GameState.pack_bounds()
	return r.grow(1) if _ring else r

func _natural(cells: Vector2i) -> Vector2:
	return Vector2(cells) * _pitch() - Vector2(GAP, GAP)

func _fit_box() -> Vector2:
	if max_fit != Vector2.ZERO:
		return max_fit
	# Four columns and three and a half rows of full-size cells: room for the 3x3
	# plus a bag's worth either way before anything shrinks.
	var box: Vector2 = Vector2(4.0, 3.5) * _pitch() - Vector2(GAP, GAP)
	return Vector2(fit_width if fit_width > 0.0 else box.x, box.y)

# THE SCALE A PACK THIS BIG IS DRAWN AT — 1 for anything that fits the box, less
# for a pack that has grown past it, never less than MIN_SCALE. Every cell shrinks
# alike, so the pack is one picture at one size rather than a 3x3 with small bags
# hanging off it.
func fit_scale() -> float:
	var need: Vector2 = _natural(_span().size)
	var box: Vector2 = _fit_box()
	return clampf(minf(box.x / need.x, box.y / need.y), MIN_SCALE, 1.0)

func _get_minimum_size() -> Vector2:
	return _natural(_span().size) * fit_scale()

func _relayout() -> void:
	update_minimum_size()
	queue_sort()
	queue_redraw()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_SORT_CHILDREN:
			_place()
		NOTIFICATION_ENTER_TREE:
			_live.append(self)
		NOTIFICATION_EXIT_TREE:
			_live.erase(self)
		NOTIFICATION_READY:
			# A grid built mid-drag (the drag-time pack is built BY the drag) never
			# hears DRAG_BEGIN, so it looks for itself.
			_set_ring(_wants_ring(_drag_data()))
			set_process(_ring)
		NOTIFICATION_DRAG_BEGIN:
			_set_ring(_wants_ring(_drag_data()))
			set_process(_ring)
		NOTIFICATION_DRAG_END:
			_ghost = {}
			_set_ring(false)
			set_process(false)
			_overlay.queue_redraw()

func _set_ring(on: bool) -> void:
	if on == _ring:
		return
	_ring = on
	_relayout()

# Where cell `cell` is drawn, grid-local.
func cell_position(cell: Vector2i) -> Vector2:
	return Vector2(cell - _top_left) * _pitch() * _scale

func _place() -> void:
	_scale = fit_scale()
	_top_left = _span().position
	var cs: Vector2 = cell_size()
	for c in get_children():
		if c is LootSlot and (c as LootSlot).slot_index >= 0:
			var slot: LootSlot = c
			slot.position = cell_position(GameState.pack_cell_of(slot.slot_index))
			slot.size = cs
			slot.scale = Vector2(_scale, _scale)
			# A big piece's anchor spans every cell it covers.
			if slot.is_filled() and slot.visible and GameState.is_big_piece(slot.entry):
				var cells: Array = []
				for s in GameState.loot_slots_of(slot.loot_index):
					cells.append(GameState.pack_cell_of(int(s)))
				# A slot can outlive its piece by a frame: Prepared (or the bin)
				# destroys a big piece, the sort lands before the grid is rebuilt,
				# and the stale slot's loot_index now covers no cell at all. It
				# keeps the one-cell place above; the rebuild is already queued.
				if cells.is_empty():
					continue
				var lo: Vector2i = cells[0]
				var hi: Vector2i = cells[0]
				for cc in cells:
					lo = Vector2i(mini(lo.x, cc.x), mini(lo.y, cc.y))
					hi = Vector2i(maxi(hi.x, cc.x), maxi(hi.y, cc.y))
				slot.position = cell_position(lo)
				slot.size = Vector2(hi - lo + Vector2i.ONE) * _pitch() - Vector2(GAP, GAP)
	for h in _handles:
		if not is_instance_valid(h) or h.bag >= GameState.pack_bags.size():
			continue
		var cells: Array = GameState.bag_cells(GameState.pack_bags[h.bag])
		var corner: Vector2i = cells[0]
		for cc in cells:
			if cc.y < corner.y or (cc.y == corner.y and cc.x < corner.x):
				corner = cc
		h.position = cell_position(corner) + Vector2(2, 2) * _scale
		h.size = Vector2(HANDLE, HANDLE)
		h.scale = Vector2(_scale, _scale)
		_clear_name_of(h)
	for a in _arts:
		if is_instance_valid(a) and a.bag < GameState.pack_bags.size():
			a.fit(_cells_rect(GameState.bag_cells(GameState.pack_bags[a.bag])))
	_overlay.position = Vector2.ZERO
	_overlay.size = size
	queue_redraw()
	_overlay.queue_redraw()

# ---------------------------------------------------------------------------
# Drawing the bags — behind the cells, so an empty cell shows the leather
# ---------------------------------------------------------------------------

func _cells_rect(cells: Array) -> Rect2:
	var lo: Vector2i = cells[0]
	var hi: Vector2i = cells[0]
	for c in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	var pad: float = GAP * 0.5 * _scale
	var at: Vector2 = cell_position(lo) - Vector2(pad, pad)
	var end: Vector2 = cell_position(hi) + cell_size() * _scale + Vector2(pad, pad)
	return Rect2(at, end - at)

func _draw() -> void:
	var base: Array = []
	for y in range(GameState.PACK_BASE.y):
		for x in range(GameState.PACK_BASE.x):
			base.append(Vector2i(x, y))
	if not GameState.pack_bags.is_empty():
		draw_style_box(UITheme.flat(ACCENT.lerp(UITheme.BG, 0.88), 6, 0, 1,
			ACCENT.lerp(UITheme.BG, 0.6)), _cells_rect(base))
	# THE BAGS' ART IS NOT DRAWN HERE but on a canvas item of its own per bag
	# (BagArt, placed in `_place`). Drawn on this one, under the slot panels, the
	# compatibility renderer painted one bag's picture solid white wherever an
	# empty cell sat over it — seen on the screen, not reasoned about. A bag with
	# no art gets a plain leather plate instead.
	for bag in GameState.pack_bags:
		if LootPassives.load_bag_art(GameState.bag_def(bag)) == null:
			draw_style_box(UITheme.flat(BAG_TINT.lerp(UITheme.BG, 0.7), 6, 0, 2,
				BAG_TINT.lerp(UITheme.BG, 0.2)), _cells_rect(GameState.bag_cells(bag)))

# The bag's picture, FILLING `rect` and turned with the bag. The art is the bag
# itself, as it is in Backpack Battles — the leather the cells sit on — so it is
# stretched over the whole footprint rather than fitted inside it. Art drawn the
# other way up from the bag's own shape gets a quarter turn of its own first — a
# safety net now that the sheets write sizes rows first, the way the art is
# painted, so no shipped bag or piece needs it. Static so the piece in your
# hand draws it the same way.
# How many quarter turns a bag's picture is drawn at: the bag's own, plus one when
# the painting runs the other way from the bag's unrotated shape.
static func art_turn(tex: Texture2D, rot: int, size_cells: Vector2i) -> int:
	var turn: int = posmod(rot, 4)
	if tex != null and size_cells.x != size_cells.y:
		var ts: Vector2 = tex.get_size()
		if (ts.x > ts.y) != (size_cells.x > size_cells.y):
			turn += 1
	return turn

static func _draw_bag_art(ci: CanvasItem, tex: Texture2D, rect: Rect2, rot: int,
		tint: Color, size_cells: Vector2i = Vector2i.ONE) -> void:
	if tex == null:
		return
	var turn: int = art_turn(tex, rot, size_cells)
	var box: Vector2 = Vector2(rect.size.y, rect.size.x) if turn % 2 == 1 else rect.size
	ci.draw_set_transform(rect.get_center(), turn * PI * 0.5, Vector2.ONE)
	ci.draw_texture_rect(tex, Rect2(-box * 0.5, box), false, tint)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# Where the bag in the air would land, over everything else.
func _draw_ghost() -> void:
	if _ghost.is_empty():
		return
	var ok: bool = bool(_ghost.get("ok", false))
	var tint: Color = UITheme.SUCCESS if ok else UITheme.DANGER
	var cs: Vector2 = cell_size() * _scale
	for c in _ghost.get("cells", []):
		_overlay.draw_style_box(UITheme.flat(Color(tint, 0.28), 6, 0, 2, tint),
			Rect2(cell_position(c), cs))

# ---------------------------------------------------------------------------
# What a slot is allowed to do — asked by LootSlot, answered here, so the rules
# live in one place rather than in every cell.
# ---------------------------------------------------------------------------

func can_drag_from(slot: LootSlot) -> bool:
	if locked or pick != null:
		return false
	# The loose piece a modal is offering is always draggable when it is drawn at
	# all — it is the offer. Pieces in the pack move only where reordering is on.
	return true if slot.slot_index < 0 else allow_reorder

# The slot a drop onto `slot` lands on: the cell under the pointer when LootSlot
# said so, the slot itself otherwise.
func _target(slot: LootSlot) -> int:
	return drop_slot if drop_slot >= 0 else slot.slot_index

# The slot under grid-local point `at`, or -1 off the pack.
func slot_at_point(at: Vector2) -> int:
	var p: Vector2 = at / (_pitch() * _scale) + Vector2(_top_left)
	return GameState.pack_slot_at(Vector2i(floori(p.x), floori(p.y)))

func can_accept(slot: LootSlot, data: Dictionary) -> bool:
	if locked:
		return false
	# A BAG IS DROPPED ON THE PACK, not in a slot: over a slot it is asking where
	# the bag would go if it were dropped here, which is the grid's question.
	if is_bag_payload(data):
		return can_accept_bag_at(slot.position + slot.get_local_mouse_position() * slot.scale, data)
	match String(data.get("kind", "")):
		"loot_move":
			# ANY SLOT BUT ITS OWN. Onto a piece swaps the two, onto an empty one moves
			# it there and leaves a hole — both are arrangements the pack can hold now
			# that a slot is a fact about the entry rather than its place in an array.
			#
			# ITS OWN SLOT TOO, once the piece in hand has been TURNED: putting it
			# back where it was, facing a new way, is how a piece is turned in place.
			#
			# A BIG PIECE lands with its top-left on the cell under the pointer, and only
			# where its shape fits (GameState.can_move_loot, §10 of the doc).
			var to: int = _target(slot)
			var from: int = int(data.get("from", -1))
			var index: int = int(data.get("index", -1))
			if to == from:
				var here = GameState.loot_items[index] if index >= 0 \
					and index < GameState.loot_items.size() else {}
				return allow_reorder and here is Dictionary \
					and int(data.get("rot", 0)) != int(here.get("rot", 0))
			return allow_reorder and GameState.can_move_loot(from, to, int(data.get("rot", 0)))
		"loot_take":
			# OFF THE FLOOR: ANY SLOT. A free one takes it; a filled one SWAPS, and the
			# piece that was there goes back to the square this one came off
			# (Overworld2.take_floor_loot). That is the answer to a full pack the
			# modal's take cannot give — the pack is full, the board is right there,
			# and a trade is a decision rather than a wall. It is also the grammar the
			# grid already speaks: dropping onto a piece has meant "swap these two"
			# since the pack was allowed to have holes in it.
			var entry: Dictionary = data.get("entry", {})
			var rot: int = int(data.get("rot", entry.get("rot", 0)))
			if data.has("floor"):
				return allow_floor_take and GameState.can_trade_into(entry, _target(slot), rot)
			# OFF A MODAL'S TABLE: INTO A FREE SLOT. "Put it here" onto an occupied one
			# has no answer that isn't a guess about which of the two the player meant
			# to move — there is nowhere to evict the loser TO. A big piece needs its
			# whole shape free.
			return allow_take and GameState.piece_fits_at(entry, _target(slot), rot)
	return false

# --- The bin ---------------------------------------------------------------
#
# Asked by LootTrash, answered here for the same reason the slots' rules are: the
# screens that draw a grid differ in the grid they build, not in a second copy
# of what a drop means.

func can_trash(data: Dictionary) -> bool:
	if locked or not allow_discard:
		return false
	match String(data.get("kind", "")):
		"loot_move":
			# A CURSE CARD never goes in the bin (docs/loot-passives.md §18).
			var index: int = int(data.get("index", -1))
			return index >= 0 and index < GameState.loot_items.size() \
				and GameState.can_leave_pack(GameState.loot_items[index])
		"loot_take":
			# The offer — or the piece off the floor — thrown away rather than taken.
			# Allowed for everything but a CURSE: a full pack is exactly when you most
			# want to say no to a piece with your hands, and a curse is the one piece
			# you are not allowed to say no to.
			return not GameState.is_curse_entry(data.get("entry", {}))
		"bag_move":
			# A BAG COMES OFF EMPTY, and only if nothing else is hanging off it —
			# binning one with loot in it would bin the loot, and one holding up
			# another bag would leave that one attached to nothing.
			return GameState.can_remove_bag(int(data.get("bag", -1)))
	return false

func trash(data: Dictionary) -> void:
	if not can_trash(data):
		return
	match String(data.get("kind", "")):
		"loot_move":
			# The bin destroys a PIECE, so it is handed the array index the payload
			# carries alongside the slot — `remove_loot_at` has never dealt in slots.
			discard_requested.emit(int(data.get("index", -1)))
		"loot_take":
			if data.has("floor"):
				floor_discarded.emit(data["floor"] as Vector2i)
			else:
				offer_discarded.emit(int(data.get("offer", -1)))
		"bag_move":
			bag_discard_requested.emit(int(data.get("bag", -1)))

func accept(slot: LootSlot, data: Dictionary) -> void:
	if is_bag_payload(data):
		accept_bag_at(slot.position + slot.get_local_mouse_position() * slot.scale, data)
		return
	match String(data.get("kind", "")):
		"loot_move":
			# The turn the hand put on it goes with it (docs/loot-passives.md §2).
			# Onto its own slot that is ALL that happens, so the grid does it and
			# redraws; anywhere else the host moves it as it always has.
			var index: int = int(data.get("index", -1))
			var to: int = _target(slot)
			if int(data.get("from", -1)) == to:
				if GameState.turn_loot(index, int(data.get("rot", 0))):
					rebuild()
				return
			moved.emit(int(data.get("from", -1)), to, posmod(int(data.get("rot", 0)), 4))
		"loot_take":
			var entry = data.get("entry", {})
			if not (entry is Dictionary) or (entry as Dictionary).is_empty():
				return
			# Taken in facing the way it was turned in hand.
			entry = (entry as Dictionary).duplicate(true)
			var rot: int = posmod(int(data.get("rot", entry.get("rot", 0))), 4)
			if rot == 0:
				entry.erase("rot")
			else:
				entry["rot"] = rot
			if data.has("floor"):
				floor_take_requested.emit(entry, maxi(0, _target(slot)),
					data["floor"] as Vector2i)
			else:
				take_requested.emit(entry, maxi(0, _target(slot)),
					int(data.get("offer", -1)))

# ---------------------------------------------------------------------------
# Bags in the air (docs/loot-passives.md §6)
# ---------------------------------------------------------------------------
#
# Two payloads carry a bag: `bag_move` — {bag, id, rot}, a bag already on the
# pack, picked up by its handle or an empty cell of it — and the ordinary
# `loot_take` whose entry is a bag, off a modal's table or the floor, which is
# kept as a `loot_take` so every surface that reacts to "a piece of loot is in the
# air" (the drag-time pack, the bin) reacts to a bag too. Both carry `rot`, and
# the piece in your hand turns it (BagPreview).

static func is_bag_payload(data) -> bool:
	if not (data is Dictionary):
		return false
	if String(data.get("kind", "")) == "bag_move":
		return true
	return String(data.get("kind", "")) == "loot_take" \
		and GameState.is_bag_entry(data.get("entry", {}))

func _drag_data():
	var vp: Viewport = get_viewport()
	return vp.gui_get_drag_data() if vp != null and vp.gui_is_dragging() else null

# Would this grid take this bag at all — the flag half of the question, before
# where. A grid that would not is not handed a ring either.
func _takes_bag(data) -> bool:
	if locked or not is_bag_payload(data):
		return false
	if String(data.get("kind", "")) == "bag_move":
		return allow_reorder
	return allow_floor_take if data.has("floor") else allow_take

func _wants_ring(data) -> bool:
	return _takes_bag(data)

func _bag_payload_size(data: Dictionary) -> Vector2i:
	var id: StringName
	if String(data.get("kind", "")) == "bag_move":
		id = StringName(data.get("id", ""))
	else:
		id = StringName((data.get("entry", {}) as Dictionary).get("id", ""))
	var def: BagData = Data.get_bag(id)
	return def.size if def != null else Vector2i.ONE

# WHERE A BAG DROPPED AT `at` (grid-local) WOULD GO.
#
# The bag covers the cell under the pointer; of the placements that do, the one
# taken is the VALID one whose middle is nearest the pointer. That is what lets
# one ring of cells around the pack be enough for any bag: point just past the
# edge and a Potion Belt runs outward from there, rather than being centred on
# the pointer and landing half on top of the 3x3. With nowhere valid, the centred
# placement is shown in red, so the player sees what is in the way.
func bag_target(at: Vector2, data: Dictionary) -> Dictionary:
	var size: Vector2i = _bag_payload_size(data)
	var rot: int = int(data.get("rot", 0))
	var ext: Vector2i = GameState.bag_extent(size, rot)
	var moving: int = int(data.get("bag", -1)) if String(data.get("kind", "")) == "bag_move" else -1
	var p: Vector2 = at / (_pitch() * _scale) + Vector2(_top_left)
	var under := Vector2i(floori(p.x), floori(p.y))
	var best: Dictionary = {}
	var best_d: float = INF
	for dy in range(ext.y):
		for dx in range(ext.x):
			var origin: Vector2i = under - Vector2i(dx, dy)
			if not GameState.can_place_bag(size, origin, rot, moving):
				continue
			var d: float = (Vector2(origin) + Vector2(ext) * 0.5).distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = {"origin": origin, "rot": rot, "ok": true}
	if best.is_empty():
		best = {"origin": Vector2i(roundi(p.x - ext.x * 0.5), roundi(p.y - ext.y * 0.5)),
			"rot": rot, "ok": false}
	best["cells"] = GameState.bag_cells_at(size, best["origin"], rot)
	return best

func can_accept_bag_at(at: Vector2, data: Dictionary) -> bool:
	if not _takes_bag(data):
		return false
	_ghost = bag_target(at, data)
	_overlay.queue_redraw()
	return bool(_ghost["ok"])

func accept_bag_at(at: Vector2, data: Dictionary) -> void:
	if not _takes_bag(data):
		return
	var t: Dictionary = bag_target(at, data)
	_ghost = {}
	_overlay.queue_redraw()
	if not bool(t["ok"]):
		return
	var origin: Vector2i = t["origin"]
	var rot: int = int(t["rot"])
	match String(data.get("kind", "")):
		"bag_move":
			# THE GRID DOES THIS ONE ITSELF. A move changes where cells are drawn and
			# nothing else — the pieces in the bag keep their slots — so there is no
			# decision in it for a host to make.
			var i: int = int(data.get("bag", -1))
			if GameState.move_bag(i, origin, rot):
				rebuild()
				bag_moved.emit(i)
		"loot_take":
			var entry: Dictionary = data.get("entry", {})
			if data.has("floor"):
				floor_bag_take_requested.emit(entry, origin, rot, data["floor"] as Vector2i)
			else:
				bag_take_requested.emit(entry, origin, rot, int(data.get("offer", -1)))

# Over the gutters and the ring — anywhere on the grid that is not a slot.
func _can_drop_data(at: Vector2, data: Variant) -> bool:
	return data is Dictionary and can_accept_bag_at(at, data)

func _drop_data(at: Vector2, data: Variant) -> void:
	if data is Dictionary:
		accept_bag_at(at, data)

# THE GHOST FOLLOWS A TURN WITHOUT A MOVE. `_can_drop_data` is only asked when
# the pointer moves, and turning the bag in your hand (R) is not a move — so while
# a bag is in the air, the ghost is re-read every frame, and cleared when the
# pointer leaves.
func _process(_delta: float) -> void:
	var data = _drag_data()
	if not _takes_bag(data):
		return
	var at: Vector2 = get_local_mouse_position()
	var inside: bool = Rect2(Vector2.ZERO, size).has_point(at)
	if not inside:
		if not _ghost.is_empty():
			_ghost = {}
			_overlay.queue_redraw()
		return
	var t: Dictionary = bag_target(at, data)
	if t != _ghost:
		_ghost = t
		_overlay.queue_redraw()

# Can a bag be picked up off this grid right now?
func can_drag_bag() -> bool:
	return allow_reorder and not locked and pick == null

func bag_payload(bag: int) -> Dictionary:
	var row: Dictionary = GameState.pack_bags[bag]
	return {"kind": "bag_move", "bag": bag, "id": StringName(row.get("id", "")),
		"rot": int(row.get("rot", 0))}

# The piece in your hand for a bag: its footprint at this grid's scale, turnable.
func bag_preview(data: Dictionary) -> Control:
	var p := BagPreview.new()
	p.data = data
	p.pitch = _pitch()
	p.cell = cell_size()
	p.home = _scale * global_scale_of(self)
	return p

# The same for a bag that is not on any grid yet (the floor, a modal's table).
static func loose_bag_preview(data: Dictionary) -> Control:
	var p := BagPreview.new()
	p.data = data
	p.cell = Vector2(LootSlot.CELL, LootSlot.CELL)
	p.pitch = p.cell + Vector2(GAP, GAP)
	p.home = 0.7
	return p


# THE BAG IN YOUR HAND. Its footprint, cell by cell, with its picture over it —
# and R or a right-click TURNS it, a quarter turn clockwise. The turn is written
# into the payload itself (Godot hands the same Dictionary to every drop target),
# so whatever it is let go over sees the bag the way it is now held.
class BagPreview extends Control:
	var data: Dictionary = {}
	# At full scale; the preview is scaled as a whole to the pack under it.
	var pitch: Vector2 = Vector2(94, 100)
	var cell: Vector2 = Vector2(88, 94)
	# The on-screen scale away from any pack.
	var home: float = 1.0

	func _process(_delta: float) -> void:
		if not is_inside_tree():
			return
		var k: float = LootGrid.scale_under(get_global_mouse_position())
		LootGrid._fit_preview(self, k if k > 0.0 else home)

	func _init() -> void:
		z_index = DRAG_Z
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _size() -> Vector2i:
		var def: BagData = Data.get_bag(_id())
		return def.size if def != null else Vector2i.ONE

	func _id() -> StringName:
		if String(data.get("kind", "")) == "bag_move":
			return StringName(data.get("id", ""))
		return StringName((data.get("entry", {}) as Dictionary).get("id", ""))

	func _input(event: InputEvent) -> void:
		var turn: bool = (event is InputEventKey and event.pressed and not event.echo
				and (event as InputEventKey).keycode == KEY_R) \
			or (event is InputEventMouseButton and event.pressed
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT)
		if not turn:
			return
		data["rot"] = posmod(int(data.get("rot", 0)) + 1, 4)
		queue_redraw()
		get_viewport().set_input_as_handled()

	func _draw() -> void:
		var size_cells: Vector2i = _size()
		var rot: int = int(data.get("rot", 0))
		var ext: Vector2i = GameState.bag_extent(size_cells, rot)
		var span: Vector2 = Vector2(ext) * pitch - (pitch - cell)
		var at: Vector2 = -span * 0.5
		for y in range(ext.y):
			for x in range(ext.x):
				draw_style_box(UITheme.flat(Color(BAG_TINT, 0.55), 6, 0, 2, BAG_TINT),
					Rect2(at + Vector2(x, y) * pitch, cell))
		LootGrid._draw_bag_art(self, LootPassives.load_bag_art(Data.get_bag(_id())),
			Rect2(at, span), rot, Color(1, 1, 1, 0.85), size_cells)


# THE ARROW ON A PIECE THAT ACTS ON A NEIGHBOUR (Blueprint copies the piece it
# points at), drawn on the edge of its cell facing that neighbour and poking into
# the gutter between the two, so the pair reads as connected. It turns with the
# piece. Any piece LootPassives.directions answers for gets one, with a head per
# direction it acts in (a Whetstone points up AND down, a Duplicator all four).
static func add_direction_arrow(cell: Control, entry: Dictionary) -> void:
	var dirs: Array = LootPassives.directions(entry)
	if dirs.is_empty():
		return
	var arrow := DirArrow.new()
	arrow.dirs = dirs
	cell.add_child(arrow)

class DirArrow extends Control:
	var dirs: Array = []
	# The first direction — what a single-arrow piece (Blueprint) points at.
	var dir: String:
		get:
			return String(dirs[0]) if not dirs.is_empty() else ""
		set(value):
			dirs = [value] if value != "" else []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		for d in dirs:
			var step: Vector2 = Vector2(LootPassives.DIRECTIONS.get(String(d), Vector2i.ZERO))
			if step == Vector2.ZERO:
				continue
			# The cell's panel insets this Control by its margin; the tip reaches past
			# the cell's own edge into the gutter.
			var pad: float = LootSlot.PAD
			var half: Vector2 = size * 0.5
			var edge: Vector2 = half + step * (half + Vector2(pad, pad))
			var tip: Vector2 = edge + step * 5.0
			var side: Vector2 = Vector2(-step.y, step.x) * 6.0
			var base: Vector2 = edge - step * 4.0
			var pts := PackedVector2Array([tip, base + side, base - side])
			draw_colored_polygon(pts, UITheme.GOLD)
			draw_polyline(PackedVector2Array([tip, base + side, base - side, tip]),
				UITheme.BG, 1.0, true)


# THE PIECE IN YOUR HAND, turnable. R or a right-click turns it a quarter clockwise:
# the turn goes into the payload (the same Dictionary every drop target is handed)
# and the picture turns to match.
class PiecePreview extends Control:
	var data: Dictionary = {}
	var cell: Control = null
	# The on-screen scale away from any pack: the one it was picked up at.
	var home: float = 1.0

	# THE SIZE OF THE SLOT UNDER IT (LootGrid.scale_under), so what is in your hand
	# is always drawn the size it will be when it lands.
	func _process(_delta: float) -> void:
		if not is_inside_tree():
			return
		var k: float = LootGrid.scale_under(get_global_mouse_position())
		LootGrid._fit_preview(self, k if k > 0.0 else home)

	func _input(event: InputEvent) -> void:
		var turn: bool = (event is InputEventKey and event.pressed and not event.echo
				and (event as InputEventKey).keycode == KEY_R) \
			or (event is InputEventMouseButton and event.pressed
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT)
		if not turn:
			return
		data["rot"] = posmod(int(data.get("rot", 0)) + 1, 4)
		show_turn()
		get_viewport().set_input_as_handled()

	func show_turn() -> void:
		if cell == null:
			return
		var rot: int = posmod(int(data.get("rot", 0)), 4)
		# A BIG PIECE CHANGES SHAPE when it turns: the cell is re-cut to its turned
		# footprint, top-left cell still under the pointer.
		var span := cell.find_child("SpanArt", true, false) as SpanArt
		if span != null:
			span.rot = rot
			span.queue_redraw()
			var ext: Vector2i = GameState.bag_extent(span.cells, rot)
			cell.size = LootGrid.span_px(ext)
		else:
			var art: Node = cell.find_child("Art", true, false)
			if art is Control:
				(art as Control).rotation = rot * PI * 0.5
		# The arrows turn with it, so the hand shows where the piece will point — a
		# big piece's too (the Hero swords carry them).
		for c in cell.get_children():
			if c is DirArrow:
				var turned_entry: Dictionary = (data.get("entry", {}) as Dictionary).duplicate() \
					if data.has("entry") else {}
				if turned_entry.is_empty() and data.has("index"):
					var i: int = int(data["index"])
					if i >= 0 and i < GameState.loot_items.size():
						turned_entry = (GameState.loot_items[i] as Dictionary).duplicate()
				turned_entry["rot"] = rot
				(c as DirArrow).dirs = LootPassives.directions(turned_entry)
				(c as DirArrow).queue_redraw()


# ONE BAG'S PICTURE, filling its footprint, under the cells. A TextureRect turned
# about its middle rather than a custom draw: custom-drawn under the slot panels,
# the compatibility renderer painted the Leather Bag solid white in some orders of
# attachment — seen on the screen twice, and not reproduced by a TextureRect.
class BagArt extends TextureRect:
	var bag: int = -1

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		stretch_mode = TextureRect.STRETCH_SCALE

	# Fill `rect` (grid-local), turned with the bag — and a quarter more when the
	# painting runs the other way from the bag (see LootGrid._draw_bag_art).
	func fit(rect: Rect2) -> void:
		if bag < 0 or bag >= GameState.pack_bags.size():
			return
		var row: Dictionary = GameState.pack_bags[bag]
		texture = LootPassives.load_bag_art(GameState.bag_def(row))
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST \
			if UITheme.is_small_art(texture) else CanvasItem.TEXTURE_FILTER_PARENT_NODE
		var turn: int = LootGrid.art_turn(texture, int(row.get("rot", 0)),
			GameState.bag_size(row))
		var box: Vector2 = Vector2(rect.size.y, rect.size.x) if turn % 2 == 1 else rect.size
		size = box
		pivot_offset = box * 0.5
		position = rect.get_center() - box * 0.5
		rotation = turn * PI * 0.5


# A NAME STARTS PAST THE BAG'S HANDLE. The tab stands in the same corner a piece's
# name does, and a long one ran under it: "BLECH RECH GRIT…" read "CH RECH GRIT…"
# (the test bot's pictures, 29 Dec 2026). Only a name that would reach it moves, so
# a short one stays centred over its picture.
const NAME_INSET := 3.0

func _clear_name_of(h: Control) -> void:
	for c in get_children():
		if not (c is LootSlot) or not (c as LootSlot).visible or not (c as LootSlot).is_filled():
			continue
		var slot: LootSlot = c
		if not Rect2(slot.position, slot.size * _scale).has_point(h.position + h.size * _scale * 0.5):
			continue
		# The row first: a piece wearing a +X has its name label inside one.
		var name: Control = slot.find_child("NameRow", true, false)
		if name == null:
			name = slot.find_child("PieceName", true, false)
		if name == null:
			return
		var edge: float = (h.position.x - slot.position.x) / _scale + h.size.x + NAME_INSET
		var wide: float = 0.0
		for l in ([name] if name is Label else name.get_children()):
			var label: Label = l
			wide += label.get_theme_font("font").get_string_size(label.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
		# Where it starts centred, and never past the piece's own first cell: a big
		# piece's middle is not where the tab is.
		var start: float = maxf(NAME_INSET, (slot.size.x - wide) * 0.5)
		name.offset_left = edge if start < edge and edge < LootSlot.CELL * 0.5 else NAME_INSET
		if name is HBoxContainer:
			_fit_name_row(name)
		return

# THE HANDLE A BAG IS PICKED UP BY — a small leather tab in its top-left cell.
# Where the pack can be rearranged it is a drag source; it is also a drop target
# that hands the question to the grid, so a drop that happens to land on a handle
# still lands.
class BagHandle extends Control:
	var grid: LootGrid = null
	var bag: int = -1

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_DRAG
		tooltip_text = "Drag to move this bag — what is in it comes too.\n" \
			+ "R or right-click while dragging turns it. Drop it on the bin to take it off (empty only)."

	func _draw() -> void:
		draw_style_box(UITheme.flat(BAG_TINT, 4, 0, 1, BAG_TINT.lerp(Color.WHITE, 0.4)),
			Rect2(Vector2.ZERO, size))
		# Six dots: the grip every drag handle wears.
		for y in range(3):
			for x in range(2):
				draw_circle(Vector2(size.x * (0.35 + 0.3 * x), size.y * (0.25 + 0.25 * y)),
					1.5, Color(1, 1, 1, 0.85))

	func _get_drag_data(_at: Vector2) -> Variant:
		if grid == null or not grid.can_drag_bag() or bag < 0 \
				or bag >= GameState.pack_bags.size():
			return null
		var data: Dictionary = grid.bag_payload(bag)
		if get_viewport() != null and get_viewport().gui_is_dragging():
			set_drag_preview(grid.bag_preview(data))
		return data

	func _can_drop_data(at: Vector2, data: Variant) -> bool:
		return grid != null and data is Dictionary \
			and grid.can_accept_bag_at(position + at * scale, data)

	func _drop_data(at: Vector2, data: Variant) -> void:
		if grid != null and data is Dictionary:
			grid.accept_bag_at(position + at * scale, data)

# WHAT FOLLOWS THE CURSOR: THE WHOLE CELL. It used to be the bare capsule, which
# made a drag look like the art had come loose from its tile — and against a grid
# of bordered cells there was nothing to line up the thing in your hand with the
# slot you were aiming it at. So the preview is the cell: same border, same art,
# same name, drawn at the loose-piece weight so it reads as picked up rather than
# as a second copy sitting in the grid.
#
# Built here rather than on LootSlot because the cell's box and body are this
# class's, and a LootSlot that named LootGrid back would be two class_names naming
# each other — a cycle Godot resolves badly. The slot asks its grid for it instead.
func drag_preview(slot: LootSlot, data: Dictionary = {}) -> Control:
	var p: Control = preview_cell(slot.entry, true, data)
	# Off any pack it keeps the size it was picked up at.
	if p is PiecePreview:
		(p as PiecePreview).home = global_scale_of(slot)
	return p

# The same cell, for a drag that starts somewhere that is not a slot at all — a
# piece picked up off the BATTLEFIELD FLOOR (§8.2, `FloorLoot`). Static, and the
# reason it is worth sharing rather than letting the board draw its own: the
# argument above is exactly as true there. A bare capsule dragged off a board
# square onto a grid of bordered cells has nothing to line up with, and the thing
# in your hand is on its way to being a cell in the pack — so it may as well
# already look like one.
#
# With the drag's payload handed in, the holder is a PiecePreview: the piece in
# your hand TURNS with R or a right-click, and the turn is written into the payload
# the drop is handed (docs/loot-passives.md §2).
static func preview_cell(entry: Dictionary, face_up: bool = true,
		data: Dictionary = {}) -> Control:
	var holder: Control = Control.new() if data.is_empty() else PiecePreview.new()
	# ABOVE WHATEVER THE DRAG SUMMONED. Godot parents the drag preview to the
	# topmost Control over the one the drag started on and moves it to the front of
	# that node's children — and then DRAG_BEGIN reaches the page, which hangs the
	# transient pack (`DragPackPanel`) off the very same node, AFTER it. Child order
	# is draw order, so the piece in your hand went behind the panel it was being
	# carried into: you dragged a loot cell at the pack and it vanished under it.
	#
	# Fixed on the preview rather than on the panel, because the panel is not the
	# only thing that can arrive mid-drag and the rule is the same for all of them:
	# the thing following the cursor is the thing on top. z_index outranks child
	# order within the canvas layer, and the cell's own children are relative to the
	# holder, so one write covers the whole preview.
	holder.z_index = DRAG_Z
	var cell := PanelContainer.new()
	cell.add_theme_stylebox_override("panel", _filled_box(entry, true))
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.size = Vector2(LootSlot.CELL, LootSlot.CELL)
	# Centred on the pointer, so the cell you are holding covers the slot you are
	# pointing at rather than hanging off one corner of it. A BIG piece is held by
	# its top-left cell, which is the cell it will land on.
	cell.position = -cell.size * 0.5
	var cells: Vector2i = GameState.piece_size(entry)
	if cells != Vector2i.ONE:
		cell.size = span_px(GameState.bag_extent(cells, int(data.get("rot", entry.get("rot", 0)))))
	cell.modulate = Color(1, 1, 1, 0.9)
	# FACE DOWN WHILE IT IS STILL A FLOOR PIECE (docs/cards-design.md §3). A card
	# picked up off the board and then dropped back on it has to end where it
	# started, and a preview that turned it face up would make drag-and-cancel a
	# free look at every card on the board — the one thing the mask exists to
	# prevent. It turns over when it lands in a slot, which is where "in the pack"
	# begins.
	cell.add_child(_cell_body(entry, Callable(), false, true, face_up,
		{"rot": int(data.get("rot", entry.get("rot", 0)))}))
	# Face down, it says nothing about what it is — its arrows included.
	if face_up:
		var held: Dictionary = entry.duplicate()
		held["rot"] = int(data.get("rot", entry.get("rot", 0)))
		add_direction_arrow(cell, held)
	holder.add_child(cell)
	if holder is PiecePreview:
		(holder as PiecePreview).data = data
		(holder as PiecePreview).cell = cell
		(holder as PiecePreview).show_turn()
	return holder

# ---------------------------------------------------------------------------
# Building one cell
# ---------------------------------------------------------------------------

# The two glows: GREEN on what the hovered piece works on, BLUE on what works on it.
const GROUP := &"pack_grid"
const GLOW_AFFECTS := Color(0.45, 0.95, 0.55)
const GLOW_AFFECTED_BY := Color(0.45, 0.75, 1.0)
var _glows: Array = []

# Light up the pieces the piece at `index` works on and is worked on by. Each glow
# is a panel laid over that piece's ANCHOR cell, which is stretched over its whole
# footprint — so a 2x1 food glows as one piece. Returns how many were lit.
func light_influence(index: int) -> int:
	clear_influence()
	if index < 0:
		return 0
	var inf: Dictionary = LootPassives.influence(index)
	for pair in [[inf["affects"], GLOW_AFFECTS], [inf["affected_by"], GLOW_AFFECTED_BY]]:
		for other in pair[0]:
			var anchor: int = GameState.loot_slot_of(int(other))
			if anchor < 0 or anchor >= get_child_count():
				continue
			var cell: Control = get_child(anchor)
			var glow := Panel.new()
			glow.name = "InfluenceGlow"
			glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
			glow.set_anchors_preset(Control.PRESET_FULL_RECT)
			glow.add_theme_stylebox_override("panel",
				UITheme.flat(Color(pair[1], 0.18), 6, 0, 3, pair[1]))
			glow.tooltip_text = ""
			cell.add_child(glow)
			_glows.append(glow)
	return _glows.size()

# Light the pack pieces in `entries` (live pack entries, by identity) in the
# GREEN of what a hovered piece works on — UseTargets' glow for a Use button.
# Anything that is not in the pack (a relic) is skipped. Returns how many were lit.
func light_targets(entries: Array) -> int:
	clear_influence()
	for e in entries:
		var at: int = GameState.loot_index_of(e)
		var anchor: int = GameState.loot_slot_of(at) if at >= 0 else -1
		if anchor < 0 or anchor >= get_child_count():
			continue
		var glow := Panel.new()
		glow.name = "TargetGlow"
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glow.set_anchors_preset(Control.PRESET_FULL_RECT)
		glow.add_theme_stylebox_override("panel",
			UITheme.flat(Color(GLOW_AFFECTS, 0.18), 6, 0, 3, GLOW_AFFECTS))
		get_child(anchor).add_child(glow)
		_glows.append(glow)
	return _glows.size()

# The hover on a piece's own button: its Use, or its Evolve (a weapon's button
# says Evolve when it can, and a passive piece that can evolve has one of its own).
func _attach_use_targets(slot: LootSlot, index: int, entry: Dictionary) -> void:
	var use: Control = slot.find_child("UseButton", true, false)
	if use != null:
		UseTargets.attach(use, func(): return UseTargets.for_index(slot.loot_index), self)
	for name in ["EvolveButton", "WeaponButton"]:
		var evo: Control = slot.find_child(name, true, false)
		if evo != null and not WeaponSystem.evolutions_ready(entry).is_empty():
			UseTargets.attach(evo, func(): return UseTargets.for_evolve(
				GameState.loot_items[slot.loot_index] if slot.loot_index >= 0
				and slot.loot_index < GameState.loot_items.size() else {}), self)

func clear_influence() -> void:
	for g in _glows:
		if is_instance_valid(g):
			g.queue_free()
	_glows.clear()

# One of a big piece's cells other than its anchor: filled, hidden, and deaf to the
# mouse, so the anchor stretched over it is what is seen and grabbed.
func _covered(slot_index: int, index: int, entry: Dictionary) -> LootSlot:
	var slot := LootSlot.new()
	slot.grid = self
	slot.slot_index = slot_index
	slot.loot_index = index
	slot.entry = entry
	slot.custom_minimum_size = Vector2(LootSlot.CELL, LootSlot.CELL)
	slot.visible = false
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return slot

# The hover card for attached bag `i` (docs/loot-passives.md §6): its name, size and
# what it does, with `note` in place of the "drag it onto the edge" line a loose
# bag carries — this one is already on the pack.
func bag_hover(i: int, note: String) -> Dictionary:
	if i < 0 or i >= GameState.pack_bags.size():
		return {}
	var row: Dictionary = GameState.pack_bags[i]
	var cfg: Dictionary = LootSystem.hover_card({"type": "bag",
		"id": row.get("id", ""), "rarity": row.get("rarity", "")})
	cfg["note"] = note
	return cfg

# The size, at full scale, of a piece `ext` cells across.
static func span_px(ext: Vector2i) -> Vector2:
	return Vector2(ext) * Vector2(LootSlot.CELL + GAP, LootSlot.CELL + GAP) - Vector2(GAP, GAP)

func _slot(slot_index: int, index: int, entry: Dictionary) -> LootSlot:
	var slot := LootSlot.new()
	slot.grid = self
	slot.slot_index = slot_index
	slot.loot_index = index
	slot.entry = entry
	slot.custom_minimum_size = Vector2(LootSlot.CELL, LootSlot.CELL)
	if entry.is_empty():
		slot.add_theme_stylebox_override("panel", _empty_box())
		# The count, said as a picture — and said in the right number of words. It
		# used to promise "room for one more" on all six free slots at once.
		var free: int = GameState.loot_space()
		slot.tooltip_text = "Empty — room for %s." % [Plural.count(free, "more piece")]
		if allow_reorder and GameState.loot_items.size() > 0:
			slot.tooltip_text += "  Drag a piece here to put it in this slot."
		if allow_take and not GameState.loot_is_full():
			slot.tooltip_text = "Drop the piece here to take it."
		# AN EMPTY CELL OF A BAG IS A HANDLE ON THE BAG, where bags can move.
		var bag: int = GameState.bag_at_slot(slot_index)
		if allow_reorder and bag >= 0:
			slot.tooltip_text += "  Drag this empty cell to move its bag."
			slot.mouse_default_cursor_shape = Control.CURSOR_DRAG
		# …AND SAYS WHICH BAG IT IS. A bag's effect (Potion Belt, Holdall, Protective
		# Purse) is about the cells it owns, so hovering one of them is where the
		# player asks what the bag does — the card leads with the bag, and the slot's
		# own line rides underneath as the note.
		if bag >= 0:
			HoverCard.attach(slot, bag_hover(bag, "▸ " + slot.tooltip_text))
		slot.add_child(_empty_body(show_use))
		return slot

	slot.add_theme_stylebox_override("panel", _filled_box(entry, false))
	slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	HoverCard.attach(slot, LootSystem.hover_card(entry))
	# THE NEIGHBOURS IT WORKS ON, AND THOSE WORKING ON IT, LIGHT UP while it is
	# hovered (LootPassives.influence): a Whetstone's weapons, a food's fellow food,
	# a Blueprint's target. Placement is the whole game of the pack, and a rule that
	# reads the cell next door should show which cell it is reading.
	slot.mouse_entered.connect(func(): light_influence(slot.loot_index))
	slot.mouse_exited.connect(clear_influence)
	var use_cb: Callable = Callable()
	if show_use:
		use_cb = func(): use_requested.emit(slot.loot_index)
	# What only the pack knows about this piece: whether a Blueprint in it is
	# copying a piece you USE (and so wears a Use button), and how far along an
	# enemy-defeat trigger is (docs/loot-passives.md §2, §11).
	var extras: Dictionary = {"rot": int(entry.get("rot", 0))}
	if not LootPassives.usable_copy(index).is_empty() or LootSystem.has_once_use(entry):
		extras["usable"] = true
	var progress: Dictionary = LootPassives.kill_progress(index)
	if not progress.is_empty():
		extras["progress"] = progress
	# The lock holds the pack STILL, it does not stop a piece being spent (see
	# `locked`) — so the Use buttons are greyed only by NORMALITY's action limit
	# (docs/loot-passives.md §18), once this game's actions are spent.
	slot.add_child(_cell_body(entry, use_cb, not GameState.can_take_action(), true, true, extras))
	# WHAT ITS BUTTON WOULD ACT ON, LIT WHILE THE BUTTON IS HOVERED (UseTargets): a
	# scroll's or a card's targets in green, an Evolve's ingredients — or a red ✕
	# on the button when there is nothing for it.
	if use_cb.is_valid():
		_attach_use_targets(slot, index, entry)
	add_direction_arrow(slot, entry)
	if pick != null:
		_dress_for_pick(slot, entry)
	# HOVER READS, DRAG MOVES, THE BUTTON SPENDS — and a click does nothing.
	#
	# A cell used to open a reading card on click (LootInfoCard), which meant two
	# screens said the same things about one piece: that card, and the Use screen
	# the button opens, which already leads with the art, the kind, the Preference
	# and what the piece does before it asks whether to spend it. The one that only
	# read was the one nothing was decided on, so it is gone; the hover card is the
	# fast read on the way past, and Use is where the piece is actually looked at.
	return slot

# A filled cell while a pick is under way: ringed in the pick's colour when it can
# be chosen (and filled with it once it has been), dimmed when it cannot. The click
# itself is LootSlot's (`_gui_input`), which hands it to `pick.choose`.
func _dress_for_pick(slot: LootSlot, entry: Dictionary) -> void:
	if pick.candidate_for(entry) == null:
		slot.modulate = Color(1, 1, 1, 0.35)
		slot.mouse_default_cursor_shape = Control.CURSOR_ARROW
		return
	var accent: Color = pick.accent
	var chosen: bool = pick.is_selected(entry)
	slot.add_theme_stylebox_override("panel", UITheme.flat(
		accent.lerp(UITheme.BG, 0.45 if chosen else 0.8), 6, 0, 3 if chosen else 2, accent))
	slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if chosen:
		var tick := Label.new()
		tick.text = "✓"
		tick.add_theme_font_size_override("font_size", UITheme.FONT_SUB)
		tick.add_theme_color_override("font_color", Color.WHITE)
		# The cell is a container and lays the label over its whole face, so the
		# corner is the TEXT's alignment rather than the label's anchors.
		tick.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		tick.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(tick)

# The art band, the name, the preference chip and (when the grid spends) the Use
# button. Static so the loose piece a modal offers is built by the same code as a
# slot in the pack — the thing being dragged and the thing it becomes have to look
# like each other or the drag reads as a swap.
# `with_name` is false for the loose piece a drop modal offers: the modal writes
# the name underneath at 18px, and the same words twice, 20 pixels apart, at two
# sizes, reads as a mistake rather than as emphasis.
# `extras` is what only the pack can say about the piece: `rot` (how it is turned),
# `usable` (a Blueprint copying a piece you use) and `progress` (kill_progress).
static func _cell_body(entry: Dictionary, use_cb: Callable, locked_now: bool,
		with_name: bool = true, face_up: bool = true, extras: Dictionary = {}) -> Control:
	# A piece with a charged trigger shows its count wherever it is drawn — on an
	# offer or in a chest as well as in the pack (LootPassives.entry_progress).
	if not extras.has("progress"):
		var loose_progress: Dictionary = LootPassives.entry_progress(entry)
		if not loose_progress.is_empty():
			extras = extras.duplicate()
			extras["progress"] = loose_progress
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", LootSlot.GAP)
	# A BIG PIECE's picture fills the whole of its footprint's art area rather than a
	# 40px square: it is a bigger thing, and it should look it.
	var cells: Vector2i = GameState.piece_size(entry)
	if cells != Vector2i.ONE:
		var span := SpanArt.new()
		span.name = "SpanArt"
		span.tex = LootSystem.art_texture(entry, face_up)
		span.cells = cells
		span.rot = int(extras.get("rot", entry.get("rot", 0)))
		span.size_flags_vertical = Control.SIZE_EXPAND_FILL
		span.custom_minimum_size = Vector2(0, LootSlot.ART_BAND)
		col.add_child(span)
		_add_progress(span, extras)
		# A WEAPON is a big piece that is USED (docs/loot-passives.md §12): its charge
		# in the corner, and Swing / Evolve where a trinket says "Passive".
		if LootSystem.is_weapon(entry):
			# In the pack the battery under it says the charge (`_weapon_button`); a
			# loose one on an offer has no button, so it wears the chip.
			if not (with_name and use_cb.is_valid()):
				span.add_child(_weapon_chip(entry))
			if with_name:
				return _overlaid(col, span, _name_label(entry, face_up),
					_weapon_button(entry, use_cb, locked_now) if use_cb.is_valid() else null)
			return col
		if with_name:
			var plate: Control = (_evolve_button(entry, use_cb) if _can_evolve(entry)
				else _passive_plate("Passive",
					"Works while it is in your pack — never spent.")) if use_cb.is_valid() else null
			return _overlaid(col, span, _name_label(entry, face_up), plate)
		return col

	# A FIXED BAND, with the art centred in it at ITS OWN SIZE. This is what lets a
	# horse dose draw oversized without making its row taller than the other two.
	var band := Control.new()
	band.custom_minimum_size = Vector2(0, LootSlot.ART_BAND)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# THE ONE PIECE A DROP MODAL OFFERS (`with_name` false — LootDropModal's single
	# offer, which prints the name and line under the cell instead) has nothing
	# else in its cell, so the band takes the WHOLE cell and the art is centred in
	# it at the pack's size, rather than 40px pinned to the top of a 104px square
	# with the rest of the frame empty. That is the screen a curse card is placed
	# on, and its first look at the curse should be the picture, not a thumbnail.
	if not with_name:
		band.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(centre)
	# A CHEST WEARS ITS POPUP'S BADGE in the pack and on the table too (the owner,
	# 18 Nov 2026): the gift with the glow behind it and its stars arced over it
	# (ItemDropModal.gift_badge), so it is the same chest everywhere it appears.
	# Decided FIRST: a picture built for a chest and then not used was a node
	# nothing owned, one per chest per redraw (the play bot, 4 Dec 2026).
	if ChestLoot.is_chest(entry):
		var badge: Control = ItemDropModal.gift_badge("🎁", ChestLoot.rank(entry),
			ChestLoot.is_boss(entry), not with_name)
		badge.name = "ChestBadge"
		centre.add_child(badge)
	else:
		centre.add_child(_cell_art(entry, with_name, face_up))

	var known: bool = LootSystem.is_identified(entry)
	_add_progress(band, extras)
	# THE PREFERENCE, IN ITS OWN COLOUR, ON THE ART — the corner the pack strip draws
	# a relic's counter in, for the same reason: the fact belongs to the picture of
	# the thing, so a grid can be read in one glance without any cell growing a
	# caption row. It is the fact that decides whether a piece is worth spending, and
	# it used to be grey body text on every surface that showed it. An unknown piece
	# gets "?" instead — the absence of a preference IS the gamble, so the badge says
	# which of the two this is rather than going missing.
	#
	# A CARD GETS NO BADGE AT ALL (docs/cards-design.md §2). It has no Preference —
	# there is no gamble for one to hint at — and the fallback "?" would say the one
	# thing that is not true of it: that this is a piece you do not know yet.
	#
	# A TRINKET GETS NONE EITHER, for the card's reason: it is not a gamble.
	# A Blueprint copying a piece you use is not passive while it does (§2).
	var passive: bool = LootPassives.is_passive(entry) and not bool(extras.get("usable", false))
	# A BAG IS NOT A GAMBLE EITHER, and is not spent: no badge, no button.
	var bag: bool = LootSystem.is_bag(entry)
	# A WEAPON is not a gamble either (docs/loot-passives.md §12).
	var weapon: bool = LootSystem.is_weapon(entry)
	# A CHEST is not a gamble: it wears its SIZE instead, in stars (ChestLoot).
	# (Its stars ride its badge, arced over the gift — see above.)
	var chest: bool = ChestLoot.is_chest(entry)
	if String(entry.get("type", "")) != "card" and not passive and not bag and not weapon \
			and not chest:
		var badge := UITheme.chip(pref_glyph(entry) if known else "?",
			UITheme.preference_color(LootSystem.preference(entry)) if known else UITheme.TEXT_FAINT,
			9)
		badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		badge.grow_vertical = Control.GROW_DIRECTION_BEGIN
		band.add_child(badge)
	# A WAND WEARS ITS COUNT IN THE OTHER CORNER (docs/wands-design.md §6.2).
	# Bottom-LEFT, because bottom-right is the Preference's and the two answer
	# different questions: what this would do to you, and how much of it there is
	# left. An UNKNOWN stick wears a `?` in the same plate rather than nothing at
	# all: the corner is how a tile reads as a wand at 40px, and a blank one would
	# say this stick has no charges rather than that you have not counted them.
	if LootSystem.is_wand(entry):
		var counted: bool = LootSystem.charges_known(entry)
		var bar: Array = LootSystem.charges(entry)
		var count := UITheme.chip("%d" % int(bar[0]) if counted else "?",
			WandSystem.WAND_COLOR if counted else UITheme.TEXT_FAINT, 9)
		count.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		count.grow_horizontal = Control.GROW_DIRECTION_END
		count.grow_vertical = Control.GROW_DIRECTION_BEGIN
		count.tooltip_text = "%d of %s left." % [int(bar[0]),
			Plural.count(int(bar[1]), "charge")] \
			if counted else "Zap it to find out what it is — and how much of it is left."
		band.add_child(count)
	# A WEAPON WEARS ITS CHARGE in the wand's corner, green once it can swing —
	# loose, that is. In the pack its battery says it (`_weapon_button`).
	if weapon and not (with_name and use_cb.is_valid()):
		band.add_child(_weapon_chip(entry))
	# A PASSIVE THAT GROWS WEARS ITS GROWTH in the same corner (Rocket's payout,
	# docs/loot-passives.md §4) — the relic strip draws an incremental relic's
	# count there too, so a number in the bottom-left reads as "how far along".
	var grown: int = int(entry.get("counter", 0))
	if passive and grown != 0:
		var tally := UITheme.chip("%+d" % grown, UITheme.GOLD, 9)
		tally.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		tally.grow_horizontal = Control.GROW_DIRECTION_END
		tally.grow_vertical = Control.GROW_DIRECTION_BEGIN
		tally.tooltip_text = "Grown by %+d so far." % grown
		band.add_child(tally)
	col.add_child(band)

	if not with_name:
		return col

	# A PASSIVE PIECE HAS NOTHING TO SPEND (docs/loot-passives.md §1), so where the
	# Use button would be it says what it is instead — at the button's own height,
	# so a row holding a trinket is exactly as tall as a row holding a scroll.
	var bottom: Control = null
	if bag:
		pass
	elif use_cb.is_valid() and GameState.is_curse_entry(entry):
		# A CURSE CARD says so where the button would be (docs/loot-passives.md §18),
		# in the curse purple: it is the piece you did not choose and cannot bin.
		bottom = _passive_plate("Curse", LootSystem.description(entry))
		bottom.add_theme_color_override("font_color", UITheme.CURSE)
	elif use_cb.is_valid() and passive and _can_evolve(entry):
		# A PASSIVE PIECE THAT CAN EVOLVE (a Garlic trinket into Soul Eater,
		# docs/loot-passives.md §13) says so where "Passive" would be.
		bottom = _evolve_button(entry, use_cb)
	elif use_cb.is_valid() and passive:
		var dir: String = LootPassives.facing(entry, LootPassives.def_for(entry))
		var copier: bool = dir != ""
		bottom = _passive_plate("Copies %s" % ARROWS.get(dir, ">") if copier else "Passive",
			"Works while it is in your pack. Copies the piece %s. Turn it to aim it." \
			% WHERE.get(dir, "to its right") \
			if copier else "Works while it is in your pack — never spent.")
	elif use_cb.is_valid():
		# "Zap" ON A WAND AND "Use" ON EVERYTHING ELSE. The word is the one place a
		# 40px tile can say that pressing this does not empty the slot — every other
		# kind's button is a goodbye and a wand's usually is not.
		var wand: bool = LootSystem.is_wand(entry)
		if weapon:
			bottom = _weapon_button(entry, use_cb, locked_now)
		else:
			var use := UITheme.confirm_button("Zap" if wand else ("Open" if chest else "Use"),
				Vector2(0, LootSlot.USE_H), UITheme.FONT_MICRO)
			use.name = "UseButton"
			use.disabled = locked_now
			# NOT "this is how an unknown one gets identified" any more: a use only
			# identifies a piece when it actually DID something (LootSystem's spend
			# paths), so a tooltip promising the lesson would be promising a lesson a
			# zap into an empty square does not buy.
			use.tooltip_text = "Spend a charge." if wand else (
				"Open it and choose a relic." if chest else "Spend it.")
			use.pressed.connect(use_cb)
			bottom = use
	return _overlaid(col, band, _name_label(entry, face_up), bottom)

# A one-cell piece's picture, in the box that turns it with the piece.
static func _cell_art(entry: Dictionary, with_name: bool, face_up: bool) -> Control:
	# BIGGER IN THE PACK, where the name and the button are laid OVER the picture
	# rather than stacked under it, so the art gets the whole square.
	# …AND THE WHOLE SQUARE on the drop modal's single offer, which has nothing else
	# in its cell (the owner, 14 Nov 2026: "make sure the image fits the whole
	# square"): the cell's inner side, edge to edge, its aspect kept. Not through
	# `art_box`, whose horse-dose third would push a capsule past the frame; the
	# "Horse Pill" chip under the cell says that instead. One or the other is built,
	# never both and one dropped: a dropped one was a node nothing freed.
	var art: TextureRect = LootSystem.art_tex(entry, LootSlot.ART_BIG, face_up) if with_name \
		else UITheme.crisp_tex(LootSystem.art_texture(entry, face_up), LootSlot.CELL - LootSlot.PAD * 2)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# BIG PAINTED ART IS SHRUNK THROUGH ITS MIPMAPS. A curse card's picture is a
	# 512px painting drawn at 64; scaled straight down it breaks into stair-steps.
	# `fit_art` hands it the mipmapped copy and the filter that reads it, the same
	# rule every other picture drawn far under its size goes through. Pixel art
	# (every card face, scroll and pill) keeps the crisp path it was already on.
	# On the single offer, pixel art goes through `fit_art` too, which draws it at a
	# WHOLE multiple of its own size in the square rather than at a fractional
	# stretch that doubles some of its pixels and not others.
	var tex: Texture2D = art.texture
	if tex != null and (not with_name or not UITheme.is_small_art(tex)):
		UITheme.fit_art(art, tex, float(art.custom_minimum_size.x))
	# THE PICTURE TURNS WITH THE PIECE (`rot`, docs/loot-passives.md §2). A
	# container resets its children's rotation, so the art sits in a plain Control
	# of its own size and turns about its middle inside it.
	var turn_box := Control.new()
	turn_box.custom_minimum_size = art.custom_minimum_size
	turn_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.name = "Art"
	art.size = art.custom_minimum_size
	art.pivot_offset = art.custom_minimum_size * 0.5
	art.rotation = posmod(int(entry.get("rot", 0)), 4) * PI * 0.5
	turn_box.add_child(art)
	return turn_box

# THE NAME AND THE BUTTON LAID OVER THE PICTURE, not stacked under it. A pack
# cell used to spend 40 of its 96 inner pixels on a name line and a Use button
# below a 40px picture; laid over it, the picture gets the whole square and the
# cell stays the same square. `art` (the band or a big piece's SpanArt) fills the
# cell; the name rides the top edge on a dark scrim, `bottom` (Use / Zap / Swing /
# Passive, or null) the bottom edge. The art's corner chips stay clear of both:
# its band is inset by the name line above and the button below.
static func _overlaid(col: VBoxContainer, art: Control, name: Control, bottom: Control) -> Control:
	col.remove_child(art)
	# Freed NOW, not queued: it was never in the tree and nothing else holds it,
	# and a queued one counted as an orphan until the frame ended.
	col.free()
	var stack := Control.new()
	stack.name = "CellBody"
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.custom_minimum_size = Vector2(0, LootSlot.cell_height())
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The picture itself spans the whole cell; the corner chips ride in the band
	# between the name and the button.
	var centre: Node = art.get_node_or_null("Centre")
	if centre != null:
		art.remove_child(centre)
		(centre as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stack.add_child(centre)
	stack.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# A SMALL PILL, CENTRED, not a bar across the cell: laid over the picture, a
	# full-width 26px button covered the bottom quarter of it. The plate keeps the
	# button's colours with its padding cut down, and it sits a hair above the
	# cell's bottom edge.
	if bottom is Button:
		_tighten(bottom as Button)
	# A charging weapon's battery keeps its own height: a Button sizes itself off its
	# text, and the battery's has none.
	if bottom != null and bottom.get_node_or_null("Battery") == null:
		bottom.custom_minimum_size = Vector2(LootSlot.USE_W, 0)
	# The button's REAL height, plus the inset it sits at, so the corner chips
	# above it stay clear.
	var below: int = 0
	if bottom != null:
		below = maxi(LootSlot.USE_H, int(ceil(bottom.get_combined_minimum_size().y))) \
			+ LootSlot.USE_INSET
	if centre != null:
		art.offset_top = LootSlot.NAME_LINE
		art.offset_bottom = -below
	else:
		# A big piece's picture IS the art node, so it keeps the whole cell and its
		# corner chips are moved in off the name and the button instead.
		for chip in art.get_children():
			if not (chip is Control):
				continue
			var c: Control = chip
			if c.anchor_top == 0.0:
				c.offset_top += LootSlot.NAME_LINE + 1
				c.offset_bottom += LootSlot.NAME_LINE + 1
			else:
				c.offset_top -= below
				c.offset_bottom -= below
	# THE NAME OVER A FADE, not a bar (the owner, 18 Nov 2026: "make the title of
	# the loot look a little better"). A flat dark band cut a hard line across the
	# top of every picture; this darkens the very top edge and is clear by the
	# foot of the name, so the art runs up behind it, and the name's own outline
	# does the rest of the work of being read.
	var fade := TextureRect.new()
	fade.name = "NameFade"
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.texture = _name_fade()
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	fade.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	fade.offset_bottom = LootSlot.NAME_LINE + 6
	stack.add_child(fade)
	# The name, and the coloured +X beside it when it wears one (`name_row`).
	for label in ([name] if name is Label else name.get_children()):
		(label as Control).add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		(label as Control).add_theme_constant_override("outline_size", 4)
	name.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE, Control.PRESET_MODE_MINSIZE)
	name.offset_left = NAME_INSET
	name.offset_right = -NAME_INSET
	name.offset_top = 1
	stack.add_child(name)
	if name is HBoxContainer:
		# On every resize of the cell, and once it is on screen in case it was sized
		# before it got there (the fit needs the theme's font, which needs the tree).
		stack.resized.connect(_fit_name_row.bind(name))
		name.tree_entered.connect(_fit_name_row.bind(name), CONNECT_DEFERRED)
	if bottom != null:
		stack.add_child(bottom)
		# PLACED AT ITS MINIMUM, and again whenever that changes: a preset sizes the
		# button off the minimum it has at that moment, and the tight face lands a
		# frame later, so a button placed once kept the taller box it started with.
		#
		# A STATIC METHOD WITH THE BUTTON BOUND, NOT A LAMBDA. This is a static func,
		# so a lambda made here has no owner, and the DEFERRED call outlived the cell
		# whenever the cell was built and freed in the same frame (the pack redraws
		# as a haul screen closes): "Lambda capture at index 0 was freed". A bound
		# argument that has been freed only fails `is_instance_valid`.
		var place := _place_bottom.bind(bottom)
		place.call()
		bottom.minimum_size_changed.connect(place)
		place.call_deferred()
	return stack

static func _place_bottom(bottom: Variant) -> void:
	if is_instance_valid(bottom):
		var b := bottom as Control
		b.size = b.get_combined_minimum_size()
		b.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM,
			Control.PRESET_MODE_MINSIZE, LootSlot.USE_INSET)

# The top-down fade behind a cell's name: shared, since every cell draws one.
static var _fade_tex: GradientTexture2D = null

static func _name_fade() -> GradientTexture2D:
	if _fade_tex != null:
		return _fade_tex
	var g := Gradient.new()
	g.set_color(0, Color(UITheme.WELL, 0.85))
	g.set_color(1, Color(UITheme.WELL, 0.0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 4
	t.height = 32
	t.fill_from = Vector2(0, 0)
	t.fill_to = Vector2(0, 1)
	_fade_tex = t
	return _fade_tex

# Cut a button's padding to a pill: every state's plate keeps its colours and
# rule, no padding above and below, 5px either side, and the micro font.
static func _tighten(btn: Button) -> void:
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		if not btn.has_theme_stylebox_override(state):
			continue
		var box: StyleBox = btn.get_theme_stylebox(state).duplicate()
		box.content_margin_top = 0
		box.content_margin_bottom = 0
		box.content_margin_left = 3
		box.content_margin_right = 3
		if box is StyleBoxFlat:
			(box as StyleBoxFlat).set_corner_radius_all(4)
		btn.add_theme_stylebox_override(state, box)
	btn.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
	btn.add_theme_font_override("font", UITheme.tight_font())
	btn.custom_minimum_size.y = LootSlot.USE_H

# "Passive" / "Copies >" where a spent piece's Use button would be — on a dark
# plate, since it is laid over the art.
static func _passive_plate(text: String, tip: String) -> Control:
	var plate := Label.new()
	plate.name = "PassivePlate"
	plate.text = text
	plate.custom_minimum_size = Vector2(0, LootSlot.USE_H)
	plate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plate.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	plate.add_theme_font_size_override("font_size", UITheme.FONT_TINY)
	plate.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	var dark := StyleBoxFlat.new()
	dark.bg_color = Color(UITheme.WELL, 0.62)
	dark.set_corner_radius_all(6)
	dark.content_margin_left = 6
	dark.content_margin_right = 6
	plate.add_theme_stylebox_override("normal", dark)
	plate.mouse_filter = Control.MOUSE_FILTER_PASS
	plate.tooltip_text = tip
	return plate

# AN UPGRADED PIECE'S +X IS COLOURED IN ITS NAME (the owner, 5 Dec 2026: "turn the
# '+2' … into that. Like have the upgrade or downgrade number colored"): "Cleave
# +1" with the "+1" in green, "-1" in red, and a roll not learned yet ("+?", "+1?")
# in light blue, since it could turn out to be either. Weapons and attacks, the two
# kinds that wear a +X (LootSystem.display_name). From 11 Nov to 5 Dec 2026 it was
# a chip on the art's top-left corner as well, which said the same thing twice.
#
# THE NUMBER IS ITS OWN LABEL beside the name, not part of it. A tile's name is one
# clipped line, and "Lightning Ri…" would lose exactly the two characters that
# matter — the reason the chip was there. In the row it is the NAME the ellipsis
# eats, never the number (`_fit_name_row`).
const HIDDEN_PLUS_COLOR := Color(0.62, 0.86, 1.0)

# {name, text, color} for a piece wearing a +X — "Cleave", "+1", green — or {}
# when it wears none (not upgraded, nothing rolled, or a card face down).
static func name_plus(entry: Dictionary, face_up: bool = true) -> Dictionary:
	var suffix: String = WeaponSystem.plus_suffix(entry)
	var full: String = LootSystem.display_name(entry, face_up)
	if suffix == "" or not full.ends_with(suffix):
		return {}
	var color: Color = HIDDEN_PLUS_COLOR if not WeaponSystem.roll_known(entry) \
		else (UITheme.SUCCESS if WeaponSystem.plus_of(entry) > 0 else UITheme.DANGER)
	return {"name": full.left(full.length() - suffix.length()),
		"text": suffix.strip_edges(), "color": color}

# The name and its coloured +X side by side, centred: `name` as it is given, and a
# "Plus" label in the +X's colour at the same size. Shared with the drop modal's
# line under a single offer, so the number is the same colour on both.
static func name_row(name: Label, plus: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "NameRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name.text = String(plus["name"])
	row.add_child(name)
	var tag := Label.new()
	tag.name = "Plus"
	tag.text = String(plus["text"])
	tag.add_theme_font_size_override("font_size", name.get_theme_font_size("font_size"))
	tag.add_theme_color_override("font_color", plus["color"])
	tag.vertical_alignment = name.vertical_alignment
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(tag)
	return row

# A CLIPPED LABEL ASKS FOR NO WIDTH, so in a row it would be squeezed to its
# ellipsis. The name is given its own width, up to what is left of the cell once
# the number has its room. Called whenever the cell is resized (`_overlaid`); a
# static method with the row bound, not a lambda (see `_place_bottom`).
static func _fit_name_row(row: Variant) -> void:
	if not is_instance_valid(row) or not (row as Control).is_inside_tree():
		return
	var r: HBoxContainer = row
	var parent: Control = r.get_parent_control()
	if parent == null or r.get_child_count() < 2:
		return
	var name: Label = r.get_child(0)
	var tag: Control = r.get_child(1)
	var room: float = parent.size.x + r.offset_right - r.offset_left \
		- tag.get_combined_minimum_size().x - r.get_theme_constant("separation")
	var want: float = ceilf(name.get_theme_font("font").get_string_size(name.text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, name.get_theme_font_size("font_size")).x) + 1.0
	var width: float = clampf(want, 0.0, maxf(0.0, room))
	if not is_equal_approx(name.custom_minimum_size.x, width):
		name.custom_minimum_size.x = width

# A WEAPON'S CHARGE, "1/3", in the bottom-left corner — green once it can swing.
static func _weapon_chip(entry: Dictionary) -> Control:
	var ready: bool = WeaponSystem.is_ready(entry)
	var wc := UITheme.chip("%d/%d" % [WeaponSystem.charges_of(entry),
		WeaponSystem.max_charges(entry)],
		UITheme.SUCCESS if ready else WeaponSystem.WEAPON_COLOR, 9)
	wc.name = "Charge"
	wc.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	wc.grow_horizontal = Control.GROW_DIRECTION_END
	wc.grow_vertical = Control.GROW_DIRECTION_BEGIN
	wc.tooltip_text = "Ready to swing." if ready \
		else "%d of %s — complete its goal for +1." % [
			WeaponSystem.charges_of(entry),
			Plural.count(WeaponSystem.max_charges(entry), "charge")]
	return wc

# A WEAPON'S BUTTON SAYS EVOLVE when it can (docs/loot-passives.md §13) — the rarer
# and bigger news — and Swing once it is full. Until then the button IS the
# battery an item wears in the relic strip (PackStrip.battery): a segment per
# charge filling left to right, and the same strip turns into Swing when the last
# one lands — so a weapon's charge reads the way an item's does (the owner, 24 Oct).
# Whether a piece that is NOT a weapon can evolve right now (a tag-based
# evolution's base: either Garlic). A weapon's own button says it (_weapon_button).
static func _can_evolve(entry: Dictionary) -> bool:
	return not LootSystem.is_weapon(entry) and not WeaponSystem.evolutions_ready(entry).is_empty()

static func _evolve_button(entry: Dictionary, use_cb: Callable) -> Button:
	var b := UITheme.confirm_button("Evolve", Vector2(0, LootSlot.USE_H), UITheme.FONT_MICRO)
	b.name = "EvolveButton"
	b.tooltip_text = "It can evolve — open it to choose."
	b.pressed.connect(use_cb)
	return b

static func _weapon_button(entry: Dictionary, use_cb: Callable, locked_now: bool) -> Button:
	var evolvable: bool = not WeaponSystem.evolutions_ready(entry).is_empty()
	var ready: bool = WeaponSystem.is_ready(entry)
	if not evolvable and not ready:
		var have: int = WeaponSystem.charges_of(entry)
		var maxc: int = WeaponSystem.max_charges(entry)
		var charging := Button.new()
		charging.name = "WeaponButton"
		charging.disabled = true
		charging.flat = true
		charging.focus_mode = Control.FOCUS_NONE
		charging.custom_minimum_size = Vector2(LootSlot.USE_W, LootSlot.USE_H - 4)
		charging.tooltip_text = "%d of %s — complete its goal for +1. Swings when full." % [
			have, Plural.count(maxc, "charge")]
		var cell: PanelContainer = PackStrip.battery(have, maxc,
			Vector2(LootSlot.USE_W, LootSlot.USE_H - 4))
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		charging.add_child(cell)
		return charging
	# Swings held: more than one only past full, which only a Battery allows.
	var swings: int = WeaponSystem.charges_of(entry) / maxi(1, WeaponSystem.max_charges(entry))
	var use := UITheme.confirm_button("Evolve" if evolvable
		else ("Swing ×%d" % swings if swings > 1 else "Swing"),
		Vector2(0, LootSlot.USE_H), UITheme.FONT_MICRO)
	use.name = "WeaponButton"
	use.disabled = locked_now
	use.tooltip_text = "It can evolve — open it to choose." if evolvable \
		else ("Aim it at the board — spends one swing's worth; %d held." % swings
			if swings > 1 else "Aim it at the board — spends every charge.")
	use.pressed.connect(use_cb)
	return use

# The piece's name, one line under the art — a row with its +X coloured beside it
# when it wears one (`name_row`).
static func _name_label(entry: Dictionary, face_up: bool) -> Control:
	var name := Label.new()
	name.name = "PieceName"
	name.text = LootSystem.display_name(entry, face_up)
	# FONT_SMALL, and an unknown piece in TEXT_DIM rather than TEXT_FAINT: at 10px
	# faint grey, the names on a haul table of two or more were the one thing on
	# the screen a stream could not read — and an unread scroll's NAME is the
	# whole of what tells two of them apart.
	name.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	name.add_theme_color_override("font_color",
		UITheme.TEXT if LootSystem.is_identified(entry) else UITheme.TEXT_DIM)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	# ONE LINE, reserved whether the name needs it or not (LootSlot.NAME_LINE), and
	# never wrapped: the cell is a square with no room for a second, and a name that
	# wrapped would push its own Use button down and make the row ragged. A long
	# name ends in an ellipsis; the hover card says the whole of it.
	name.autowrap_mode = TextServer.AUTOWRAP_OFF
	name.clip_text = true
	name.custom_minimum_size = Vector2(0, LootSlot.NAME_LINE)
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plus: Dictionary = name_plus(entry, face_up)
	if plus.is_empty():
		return name
	var row: HBoxContainer = name_row(name, plus)
	row.custom_minimum_size = Vector2(0, LootSlot.NAME_LINE)
	return row

# HOW FAR ALONG AN ENEMY-DEFEAT TRIGGER IS — "2/6" — on the art's top-right corner
# (docs/loot-passives.md §11). The corner the incremental relics' counts are read in
# on the strip, in the same gold, so a number on a piece reads as "how far along".
# Top-right because the bottom corners are the Preference's and a wand's count.
# Brighter when a food beside it has lowered the target.
static func _add_progress(on: Control, extras: Dictionary) -> void:
	var progress: Dictionary = extras.get("progress", {})
	if progress.is_empty():
		return
	var foods: Array = progress.get("foods", [])
	var ready: bool = bool(progress.get("ready", false))
	# READY: a move beside more food brought the target down to what it already
	# holds, so it pays on its NEXT charge (docs/loot-passives.md §11) — said on the
	# piece rather than left as a "3/3" that looks like it should have gone off.
	# ⚡ AND A READABLE SIZE: this is the piece's charge, the number a food is
	# all about, and at 9px with no symbol it read as a stray tag.
	# A count of GAMES (Ethereal, docs/loot-passives.md §18) wears no ⚡: the bolt
	# says "charge", and a game finished is not one.
	var games: bool = String(progress.get("unit", "charge")) == "game"
	var chip := UITheme.chip("⚡+1" if ready else ("%d/%d" if games else "⚡%d/%d") % [
			int(progress["have"]), int(progress["need"])],
		UITheme.ACCENT if ready else UITheme.SUCCESS if not foods.is_empty() else UITheme.GOLD,
		UITheme.FONT_SMALL)
	chip.name = "Progress"
	chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	chip.tooltip_text = ("Ready — it pays on its next charge." if ready
		else "%d of %s played — it goes after the last." % [
			int(progress["have"]), Plural.count(int(progress["need"]), "game")] if games
		else "%d of %s toward its next trigger." % [
			int(progress["have"]), Plural.count(int(progress["need"]), "charge")])
	if not foods.is_empty():
		chip.tooltip_text += "\nNeeds %d fewer for the food beside it." % foods.size()
	on.add_child(chip)

# A BIG PIECE'S PICTURE, filling the art area of its footprint and turned with the
# piece — and a quarter more when the painting runs the other way from the piece's
# own shape (none do, since sizes are written rows first), the rule bags follow
# (LootGrid.art_turn). Drawn rather than a TextureRect because a container resets
# its children's rotation.
class SpanArt extends Control:
	# PIXEL ART STAYS PIXEL ART AT THIS SIZE. A custom draw takes the project's
	# default filter (linear), and a 16px Whip blown up across a 2x2 footprint came
	# out a soft orange smear — the one place in the pack the theme's crisp rule
	# (UITheme.apply_crisp) never reached. Decided when the picture is handed in,
	# because the filter belongs to the CanvasItem and not to the draw call.
	var tex: Texture2D = null:
		set(v):
			tex = v
			texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST \
				if UITheme.is_small_art(v) else CanvasItem.TEXTURE_FILTER_PARENT_NODE
			queue_redraw()
	var cells: Vector2i = Vector2i.ONE
	var rot: int = 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = false

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _draw() -> void:
		if tex == null:
			return
		var turn: int = LootGrid.art_turn(tex, rot, cells)
		var box: Vector2 = Vector2(size.y, size.x) if turn % 2 == 1 else size
		var ts: Vector2 = tex.get_size()
		var k: float = minf(box.x / ts.x, box.y / ts.y)
		var d: Vector2 = ts * k
		draw_set_transform(size * 0.5, turn * PI * 0.5, Vector2.ONE)
		draw_texture_rect(tex, Rect2(-d * 0.5, d), false)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# The Preference as ONE CHARACTER, for the badge on the art. The word itself is
# still on the hover, the card and both modals — this is the corner of a 40px tile,
# and "Positive" does not go there. Deliberately ASCII: a new glyph in the source
# has to be baked into the subsetted fonts (tools/build_glyph_font.py), and a
# plus sign is not worth a font rebuild.
static func pref_glyph(entry: Dictionary) -> String:
	match LootSystem.preference(entry):
		"Positive":
			return "+"
		"Negative":
			return "-"
		"Neutral":
			return "="
	return "?"

static func _empty_body(with_use: bool) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, LootSlot.cell_height(with_use))
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer

# A known piece wears its accent at full strength; an unknown one is dimmed to the
# panel, which is the same "you have not learned this yet" the name says.
static func _filled_box(entry: Dictionary, loose: bool) -> StyleBoxFlat:
	var known: bool = LootSystem.is_identified(entry)
	# SEE-THROUGH IN THE PACK, so the bag a piece sits in still shows under it — the
	# bag is what gives the pack its shape (docs/loot-passives.md §6), and an opaque
	# purple tile over every filled cell hid exactly the leather that says which bag
	# owns it. A loose offer has no bag under it and keeps its solid plate.
	var fill: Color = ACCENT.lerp(UITheme.BG, 0.78 if loose else 0.86)
	if not loose:
		fill.a = PACK_FILL_ALPHA
	return UITheme.flat(fill, 6, 4,
		2 if loose else 1,
		ACCENT if loose else ACCENT.lerp(UITheme.BG, 0.3 if known else 0.65))

const PACK_FILL_ALPHA := 0.55

static func _empty_box() -> StyleBoxFlat:
	return UITheme.flat(Color(0, 0, 0, 0.20), 6, 4, 1, ACCENT.lerp(UITheme.BG, 0.85))
