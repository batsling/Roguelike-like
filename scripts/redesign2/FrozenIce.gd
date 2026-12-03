extends Control

# THE ICE A FROZEN BODY IS DRAWN IN (Freeze, the owner, 29 Nov 2026), in the
# SHAPE OF ITS FOOTPRINT: an L-shaped enemy freezes into an L of ice, not a block
# over its whole box with an empty notch inside it that a body could walk into.
#
# The stand-in look of images2.0/units/FrozenBody.png (tools/oneshots/
# _freeze_art.py), drawn rather than stretched, so it can take any shape: the
# cells the body filled are merged into one outline, pulled in from the edge,
# its outer corners rounded, filled with pale translucent blue and stroked with
# a light rim, with two streaks of shine in the top-left cell. Until someone draws
# the ice for real.
#
# Reached by path (BattlefieldView.FROZEN_ICE), not by class name: the board is
# the only thing that draws it.

# The stand-in's own proportions, as fractions of one cell (FrozenBody.png at
# 100 px: the block 6 px in from the edge, a 12 px corner, a 5 px rim).
const MARGIN := 0.06
const RADIUS := 0.12
const RIM := 0.05
const FILL := Color(170 / 255.0, 220 / 255.0, 1.0, 150 / 255.0)
const RIM_COLOR := Color(235 / 255.0, 248 / 255.0, 1.0)
const SHINE := Color(1, 1, 1, 200 / 255.0)

# The cells, relative to the box's top-left (Vector2i(col, row)), the size of one
# cell and the gap between two. Set before the node is drawn.
var cells: Array = []
var cell: float = 64.0
var gap: float = 0.0
# A MASK rather than ice: the outline filled solid and nothing else, for the
# board to clip the enemy's picture to (clip_children), so no part of an L-shaped
# enemy's sprite sits outside its L of ice.
var solid: bool = false

# The ice's outline as one polygon in this node's coordinates: the cells' squares
# (each reaching over the gap to a neighbour it touches) merged, pulled in by the
# margin, with round outer corners. Empty when there is nothing to draw.
func outline() -> PackedVector2Array:
	var have: Dictionary = {}
	for c in cells:
		have[c] = true
	var merged: Array = []
	# NEIGHBOUR BY NEIGHBOUR, so every square joins one that is already in: in the
	# sheet's order an L's first two cells need not touch, and the union of two
	# squares that don't is two polygons, one of which would be lost.
	for c: Vector2i in _joined_order(have):
		var at := Vector2(c.x, c.y) * (cell + gap)
		var size := Vector2(cell, cell)
		if have.has(c + Vector2i(1, 0)):
			size.x += gap
		if have.has(c + Vector2i(0, 1)):
			size.y += gap
		var square := PackedVector2Array([at, at + Vector2(size.x, 0), at + size,
			at + Vector2(0, size.y)])
		merged = _union(merged, square)
	if merged.is_empty():
		return PackedVector2Array()
	var shape: PackedVector2Array = merged[0]
	# In by the margin AND the corner, then back out by the corner with round joins:
	# what is left is the shape pulled in by the margin with its outer corners
	# rounded, and its inner (concave) corners still square.
	var r: float = RADIUS * cell
	var shrunk: Array = Geometry2D.offset_polygon(shape, -(MARGIN * cell + r),
		Geometry2D.JOIN_MITER)
	if shrunk.is_empty():
		return PackedVector2Array()
	var rounded: Array = Geometry2D.offset_polygon(shrunk[0], r, Geometry2D.JOIN_ROUND)
	return rounded[0] if not rounded.is_empty() else PackedVector2Array()

# The cells in an order where each touches one before it (a walk out from the
# first), then any the walk never reached.
func _joined_order(have: Dictionary) -> Array:
	if cells.is_empty():
		return []
	var out: Array = [cells[0]]
	var seen: Dictionary = {cells[0]: true}
	var i: int = 0
	while i < out.size():
		var c: Vector2i = out[i]
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if have.has(n) and not seen.has(n):
				seen[n] = true
				out.append(n)
		i += 1
	for c in cells:
		if not seen.has(c):
			out.append(c)
	return out

# Fold one more square into the polygons so far. Squares that touch share an edge,
# so the union is one polygon (the footprint is always one connected piece).
func _union(so_far: Array, square: PackedVector2Array) -> Array:
	if so_far.is_empty():
		return [square]
	var out: Array = Geometry2D.merge_polygons(so_far[0], square)
	# The outer outline comes first; a footprint has no holes to follow it.
	return [out[0]] if not out.is_empty() else so_far

func _draw() -> void:
	var shape: PackedVector2Array = outline()
	if shape.size() < 3:
		return
	if solid:
		draw_colored_polygon(shape, Color.WHITE)
		return
	draw_colored_polygon(shape, FILL)
	var w: float = RIM * cell
	var rim: Array = Geometry2D.offset_polygon(shape, -w * 0.5, Geometry2D.JOIN_ROUND)
	if not rim.is_empty():
		var line: PackedVector2Array = rim[0]
		line.append(line[0])
		draw_polyline(line, RIM_COLOR, w, true)
	# The shine, in the top-left cell (the first in reading order): the stand-in's
	# two streaks across its upper left.
	var first: Vector2i = cells[0]
	for c: Vector2i in cells:
		if c.y < first.y or (c.y == first.y and c.x < first.x):
			first = c
	var o := Vector2(first.x, first.y) * (cell + gap)
	draw_line(o + Vector2(0.24, 0.46) * cell, o + Vector2(0.46, 0.24) * cell,
		SHINE, 0.05 * cell, true)
	draw_line(o + Vector2(0.26, 0.64) * cell, o + Vector2(0.64, 0.26) * cell,
		SHINE, 0.03 * cell, true)
