class_name RouteLadder
extends RefCounted

const LateCovers := preload("res://scripts/ui/LateCovers.gd")

# RouteLadder — the shortest-path DAG drawn as a MAP: left to right, one column
# per step of the road, the games in each column spread over the height they are
# given and nudged a little off their grid, with ink arrows between them.
#
# This used to live inside RunMapModal as `_build_graph` + `_node_box` + the
# GraphCanvas inner class, and it stayed there for as long as the map window was
# the only thing that wanted it. It isn't any more: GameChoiceModal — the popup a
# card opens — shows the same map for the game being considered, because "what
# does taking this do to my route" is the whole question that popup exists to
# answer. Two callers, so the drawing moves here and both ask for it the same way.
#
# The caller owns the MODEL (which route, at what zoom, what is on offer, how much
# room there is) and passes it in; this only knows how to lay a DAG out and paint
# it. RunMapModal keeps everything else it had — the window, the drag, the zoom
# buttons, the node card — and hands the boxes' clicks back through `on_node`.
#
# WHY LEFT TO RIGHT, AND WHY SCATTERED (the map redesign). It was a top-to-bottom
# ladder of 150x68 name boxes, and the widest layer of a route — a median of 7
# games, 14 at the 90th percentile, 20 at worst — is what decided its width: a
# row of wide boxes in a 16:9 window shrank until most names were ellipses. A
# column of short boxes stacks that same layer down the window's height instead,
# and the depth (6 steps at the median, 9 at most) runs along its width. Each
# column's games are spread over the whole height, so a sparse column does not
# sit in a clump in the middle of empty space, and nudged off the grid by a hash
# of the game, so the same route always looks the same and still reads as a map
# rather than a spreadsheet.

# --- role colours --------------------------------------------------------------
# The node CARD's blank cover (no art) still sits on the old path fill. The map
# itself wears UITheme's role colours on each cover's frame (node_box).
const COL_PATH_BG := UITheme.BORDER

# --- the paper (the owner, 13 Dec 2026: "a cleaner version of the optimal map") -
#
# The route is drawn on the same aged, ruled paper as the owner's drawn map
# (MapView's MAP_PAPER / MAP_INK — copied, not referenced, because MapView is a
# screen the run page only loads on demand and this file is in the page's
# compile, test_page_load.gd). On paper the light arrow green and the gold of a
# key road wash out, so the lines take darker inks of the same hues.
const PAPER := Color(0.910, 0.851, 0.710)
const PAPER_RULE := Color(0.835, 0.769, 0.616)
const INK := Color(0.227, 0.149, 0.078)
const CAPTION_BG := Color(0.953, 0.902, 0.784)
# The arrows are a darker shade of the paper itself (the owner, 15 Dec 2026:
# lighter than the near-black ink they were, which itself replaced a green that
# read oddly), so the covers carry the map and the lines sit back.
const LINE_SHADE := 0.55
const ARROW_ON_PAPER := Color(PAPER * LINE_SHADE, 1.0)
const KEY_ON_PAPER := Color(0.70, 0.48, 0.05)
# The road you have walked, behind you: the full map's path-taken green, darkened
# to hold on paper.
const WALKED_ON_PAPER := Color(0.18, 0.47, 0.25)
const RULE_EVERY := 28.0

# --- layout (pre-zoom) -------------------------------------------------------
#
# A box's natural size when the map is drawn with no room given (the window over
# the star chart, which sizes itself to the map rather than the other way round).
# A box is a COVER with its name on a paper chip UNDER it (the box's last
# `caption_h` pixels), so it is drawn closer to a cover's shape than the old
# 190x44 name strip was.
# TALL, for the WHOLE COVER (the owner, 15 Dec 2026: "show the full cover art"):
# every game's cover is 3:4, and a box's art area is drawn at that shape
# (`cover_rect`) rather than cropped to the box.
const BOX := Vector2(116, 150)
const COVER_ASPECT := 0.75
# EVERY COVER IS DRAWN A LITTLE SMALLER THAN ITS BOX (the owner, 15 Dec 2026: "a
# little smaller so it looks cleaner"), centred in it: the paper round each one
# is the air between them. Roads, frames and markers meet the cover (cover_rect).
const COVER_SCALE := 0.82
const COL_GAP := 40.0          # between columns, at the natural size
const COL_GAP_MIN := 18.0      # …squeezed to no less than this when room is tight
const COL_GAP_MAX := 160.0     # …and never spread wider than this when it isn't
const ROW_GAP := 10.0          # between boxes stacked in the densest column
const PAD := 22.0              # around the whole map, at the natural size
const ROOM_PAD := 10.0         # …and when it is sized to the room it is given
# The band along the top that names each column ("step 2").
const HEADER_H := 22.0
# Sized to a room, a box is never smaller than this — past it the cover is a
# smudge and the name has nowhere to go, and SCROLLING the bigger route is the
# better deal (the owner asked for exactly that) — and never taller than
# BOX_MAX_H, past which a sparse route's boxes would be posters.
const BOX_MIN := Vector2(96, 130)
const BOX_MAX_H := 190.0
# How far a box may stray from its slot, as a share of the slot's spare room.
const JITTER_Y := 0.4
# NO SIDEWAYS NUDGE any more: a column's covers share their left and right edges.
# With boxes the width of a cover, a nudged neighbour stuck out far enough that a
# steep arrow leaving its column clipped it, and `route_around` then bent that
# arrow out round the whole column, along the paper's top or bottom edge. Lined
# up, an arrow leaving a right edge cannot cross a box of its own column.
# A box at least this wide keeps the ⚔/⛓ corner badge and the strip it sits in.
# Narrower, the badge would sit on the name; the counts are in its hover anyway.
const WIDE_W := 96.0

# A node's identity ON A MAP is (depth, game) — not the game.
#
# Every edge carries its endpoints' DEPTHS, and the map places by them. A
# shortest-path DAG holds each game once, but keying by (depth, id) costs nothing
# and keeps a route spliced together by hand (a Rift Key's, GameChoiceModal
# _key_route) from merging two boxes into one if it ever visits a game twice.
# (It was written for pinned routes, which doubled back; pinning is gone.)
static func node_key(depth: int, id: StringName) -> String:
	return "%d|%s" % [depth, id]

# What a node is called on a map. Every box is named as itself, the Amulet
# included.
#
# It used to have a `hide_amulet` mode that drew the destination as
# "The Amulet — ???" on a start-picker map, so the panel gave away the DISTANCE
# and nothing else. That is gone: the Amulet is named everywhere it appears, from
# the first screen of the run onwards. Choosing a start is a routing decision, and
# a routing decision made towards an unnamed box is a decision made on the shape
# of the road alone — the games the road actually runs through, and the one it
# ends on, are the whole substance of it.
# What stands on the node NOW: a transmute — the verb's, or every one the
# Collapse makes (docs/fracture-design.md §7) — paints a different game onto it.
static func node_name(id: StringName) -> String:
	var game: GameData = GameLoop2.game_at(id)
	return game.display_name if game != null else String(id)

# Build the map for one route. `cfg` is the model:
#
#   data         Dictionary  {layers, edges} from RunGraph.shortest_path_dag
#   current      StringName  the first column — where you stand, or would stand
#   amulet       StringName  the last column
#   choice_ids   Dictionary  offered-right-now slots -> true (flagged on the map)
#   zoom         float       1.0 = natural size (or the room's size, given a room)
#   preview      bool        the route from a game only being considered
#   on_node      Callable    (id: StringName, depth: int) -> void; unset = inert boxes
#   key_rifts    Dictionary  optional: {game id: [dest ids]} — where a Rift Key
#                            could open a road two steps on (dashed gold, 🗝)
#   room         Vector2     optional: the view's size. Given one, the map is
#                            SIZED TO IT — boxes, gaps and spread — and zoom
#                            scales from there; without one it is drawn at its
#                            natural size and the caller fits the window to it.
#   origin       StringName  optional: where you actually stand, when the first
#                            column is NOT it — a preview's game, or the offering
#                            on the ranked map. Drawn as your token in a column of
#                            its own before it, with a road into each of its games,
#                            so the map reads "you → this game → … → the Amulet".
#   frame_colors Dictionary  optional: game id -> Color, the frame of a first-column
#                            game and the road into it from your token.
#   history      Array       optional: the run's road so far, oldest first, one
#                            {options, chosen} per stop, the last the game you
#                            stand on. The stops BEHIND you are drawn as columns
#                            to the left (scroll back to them), each game in the
#                            spot it stood in when it was picked, the others it
#                            was picked over dimmed beside it; your own game
#                            stands in its spot too, its rivals dimmed round it.
#   stubs        Dictionary  optional: game id -> String. A first-column game whose
#                            road is NOT drawn: its road in from you is dashed and
#                            the string ("+2") rides on a chip over its cover.
#   focus        StringName  optional: the first-column game whose road is drawn.
#                            Past LONG_COLUMN games it stands in the column's middle.
#
# Returns the canvas: a Control whose custom_minimum_size is the map's real
# extent, so the caller can fit a window to it.
#
# A FIRST COLUMN LONGER THAN THIS IS A LIST (a Dash from a hub: up to 177 games),
# more than the window shows at once, and the map is not sized to it. Every game on it stays, scrolled to; the picked
# one stands in its middle, beside your token, and the road from it is laid out in
# one window's height there. Spread over the column's height instead, the road ran
# off the top or the bottom of the window (the owner, 30 Dec 2026).
const LONG_COLUMN := 5

static func build(cfg: Dictionary) -> Control:
	var data: Dictionary = tuck(cfg.get("data", {}), int(cfg.get("through_limit", THROUGH_LIMIT)))
	var edges: Array = data.get("edges", [])
	var layers: Array = order_layers(data.get("layers", []), edges)
	var tucked: Dictionary = data.get("tucked", {})
	var zoom: float = float(cfg.get("zoom", 1.0))
	var canvas := GraphCanvas.new()
	if layers.is_empty():
		var empty := Label.new()
		empty.text = "The Amulet can't be reached from here."
		empty.add_theme_color_override("font_color", INK)
		empty.position = Vector2(PAD, PAD)
		canvas.custom_minimum_size = Vector2(420, 80)
		canvas.add_child(empty)
		return canvas

	# YOUR TOKEN AHEAD OF A PREVIEW: a column of its own, so the first column is
	# still the game being considered and every depth the DAG carries still means
	# what it did. `off` shifts the DAG's columns right by one to make room.
	var origin: StringName = cfg.get("origin", &"")
	if (layers[0] as Array).has(origin):
		origin = &""
	var off: int = 0 if origin == &"" else 1
	var cols: int = layers.size() + off
	var focus: StringName = cfg.get("focus", &"")
	var long: bool = origin != &"" and (layers[0] as Array).size() > LONG_COLUMN \
		and (layers[0] as Array).has(focus)
	if long:
		(layers[0] as Array).erase(focus)
		(layers[0] as Array).insert((layers[0] as Array).size() / 2, focus)
	var densest: int = 1
	for i in range(layers.size()):
		if i > 0 or not long:
			densest = maxi(densest, (layers[i] as Array).size())

	# THE ROAD BEHIND YOU (the owner, 15 Dec 2026: "scroll back to see the path
	# they took … in the same spot that the player chose it"). `you` is the game
	# under your feet: the origin token, or the first column's one box.
	var you: StringName = origin
	if you == &"" and not bool(cfg.get("preview", false)) and (layers[0] as Array).size() == 1 \
			and StringName(layers[0][0]) == StringName(cfg.get("current", &"")):
		you = StringName(cfg.get("current", &""))
	var history: Array = cfg.get("history", [])
	var past: Array = []           # the stops before yours: [{options, chosen}]
	var here: Array = []           # what YOUR game was picked from, it among them
	if you != &"" and not history.is_empty() \
			and StringName((history.back() as Dictionary).get("chosen", &"")) == you:
		past = history.slice(0, history.size() - 1)
		here = (history.back() as Dictionary).get("options", [])
		if not here.has(you):
			here = []
	for st in past:
		densest = maxi(densest, maxi(1, ((st as Dictionary).get("options", []) as Array).size()))
	densest = maxi(densest, here.size())

	# THE BOX IS THE COVER'S SHAPE (the owner, 15 Dec 2026): 3:4, with no paper
	# above and below a cover in a box taller than it.
	var box: Vector2 = Vector2(minf(BOX.x, (BOX.y - 2.0) * COVER_ASPECT), BOX.y) * zoom
	var gap: float = COL_GAP * zoom
	var pad: float = PAD * zoom
	var header: float = HEADER_H * clampf(zoom, 0.8, 1.4)
	var room: Vector2 = cfg.get("room", Vector2.ZERO)
	var inner := Vector2.ZERO
	if room.x > 0.0 and room.y > 0.0:
		# SIZED TO THE ROOM, each axis on its own: a map short of width still takes
		# the height it has spare, rather than one zoom shrinking both. The gap
		# gives way first (down to COL_GAP_MIN), then the boxes — and never past
		# BOX_MIN: a route bigger than that scrolls.
		pad = ROOM_PAD
		inner = room - Vector2(pad, pad) * 2.0 - Vector2(0.0, header)
		gap = clampf((inner.x - cols * BOX_MIN.x) / maxf(1.0, cols - 1), COL_GAP_MIN, COL_GAP)
		box.x = clampf((inner.x - (cols - 1) * gap) / cols, BOX_MIN.x, BOX.x)
		box.y = clampf((inner.y - (densest - 1) * ROW_GAP) / densest, BOX_MIN.y, BOX_MAX_H)
		# …then to the cover's shape: as wide as the height allows when the room
		# has the width (a tall window draws bigger covers, not taller paper), as
		# tall as the width allows when it hasn't.
		var widest: float = (inner.x - (cols - 1) * COL_GAP_MIN) / cols
		var w: float = clampf((box.y - 2.0) * COVER_ASPECT, BOX_MIN.x, maxf(BOX_MIN.x, widest))
		box = Vector2(w, minf(box.y, w / COVER_ASPECT + 2.0))
		gap = clampf((inner.x - cols * box.x) / maxf(1.0, cols - 1), COL_GAP_MIN, COL_GAP)
		box *= zoom
		gap *= zoom
	var need := Vector2(cols * box.x + (cols - 1) * gap,
		densest * box.y + (densest - 1) * ROW_GAP * zoom)
	# NO NAME UNDER A COVER (the owner, 15 Dec 2026): the cover is whole, so it is
	# the name, and the box's height is all cover. The name is the hover — a
	# bundle's "X to Y" too.
	var cap_h: float = 0.0
	var extra: Dictionary = {}     # "depth|id" -> height past a box's own
	for i in range(layers.size()):
		var tall: float = 0.0
		# A bundle draws no title any more (the owner, 15 Dec 2026: "get rid of the
		# x to y title"): it is a box like any other, named in its hover and on
		# the page it opens.
		var n: int = (layers[i] as Array).size()
		need.y = maxf(need.y, n * box.y + tall + (n - 1) * ROW_GAP * zoom)
	# …and the columns behind you, which are never taller than their offering.
	need.y = maxf(need.y, densest * box.y + (densest - 1) * ROW_GAP * zoom)
	# The STAGE the columns spread over: the room (within reason) when there is
	# one, the map's own extent when there isn't. Never narrower than the map
	# needs — zoomed past the room, the map scrolls.
	var stage: Vector2 = need
	if inner.x > 0.0:
		stage.x = clampf(inner.x, need.x, cols * box.x + (cols - 1) * COL_GAP_MAX * zoom)
		stage.y = maxf(need.y, minf(inner.y, need.y * 2.2 + 60.0 * zoom))
	# …and the height of it everything but a long first column keeps to, in the
	# middle: the whole stage without one.
	var band: float = stage.y
	if long:
		var rest: float = densest * box.y + (densest - 1) * ROW_GAP * zoom
		band = clampf(maxf(inner.y, rest), rest, stage.y)
	var band_top: float = (stage.y - band) * 0.5

	# Each column spread over the stage's height, its games nudged off their slots.
	# Not the first column or the last: they hold you and the Amulet alone, and the
	# road reads from a fixed start to a fixed end.
	var rects: Dictionary = {}     # "depth|id" -> Rect2 (in canvas space)
	var talls: Dictionary = {}     # a bundle's whole rect, its title included
	var step_x: float = (stage.x - box.x) / float(maxi(1, cols - 1))
	if cols == 1:
		step_x = box.x + gap
	# The road behind you hangs off the LEFT of the map as it would be without it,
	# so the room is still the room for the road ahead; the view scrolls back.
	var back_x: float = past.size() * step_x
	var top_left := Vector2(pad + back_x, pad + header + band_top)
	for i in range(layers.size()):
		var c: int = i + off            # the column it is DRAWN in
		var layer: Array = layers[i]
		# The column's free height shared out evenly between its games: with no
		# bundle in it, the same slots as ever; a bundle's title takes its share.
		var used: float = 0.0
		for id in layer:
			used += box.y + float(extra.get(node_key(i, StringName(id)), 0.0))
		var list: bool = long and i == 0
		var spacing: float = maxf(0.0, ((stage.y if list else band) - used) / float(layer.size()))
		var y: float = spacing * 0.5 - (band_top if list else 0.0)
		for j in range(layer.size()):
			var id := StringName(layer[j])
			var key: String = node_key(i, id)
			var h: float = box.y + float(extra.get(key, 0.0))
			var nudge := Vector2.ZERO
			if c != 0 and c != cols - 1 and not list:
				nudge.y = jitter(key, 2) * maxf(0.0, spacing - ROW_GAP * zoom) * JITTER_Y
			var x: float = (stage.x - box.x) * 0.5 if cols == 1 else c * step_x
			rects[key] = Rect2(Vector2(x, y) + nudge + top_left, box)
			if h > box.y:
				talls[key] = Rect2(rects[key].position, Vector2(box.x, h))
			y += h + spacing
	var origin_rect := Rect2()
	if origin != &"":
		origin_rect = Rect2(Vector2(0.0, (band - box.y) * 0.5) + top_left, box)
	# Your game in the spot it was picked from, and the stops behind you in theirs.
	var past_boxes: Array = []     # [id, Rect2, chosen?, step] to draw
	var walked: Array = []         # the chosen boxes, oldest first, yours last
	for h in range(past.size()):
		var st: Dictionary = past[h]
		var chosen := StringName(st.get("chosen", &""))
		var opts: Array = st.get("options", [])
		if not opts.has(chosen):
			opts = [chosen]
		var x: float = top_left.x + (h - past.size()) * step_x
		for j in range(opts.size()):
			var r := Rect2(Vector2(x, top_left.y + spot_y(j, opts.size(), band, box.y)), box)
			var is_it: bool = StringName(opts[j]) == chosen
			past_boxes.append([StringName(opts[j]), r, is_it, h + 1])
			if is_it:
				walked.append(r)
	if you != &"":
		var you_key: String = node_key(0, you)
		var you_rect: Rect2 = origin_rect if origin != &"" else rects.get(you_key, Rect2())
		if not here.is_empty():
			var j: int = here.find(you)
			you_rect.position.y = top_left.y + spot_y(j, here.size(), band, box.y)
			for k in range(here.size()):
				if k != j:
					past_boxes.append([StringName(here[k]), Rect2(Vector2(you_rect.position.x,
						top_left.y + spot_y(k, here.size(), band, box.y)), box), false,
						past.size() + 1])
			if origin != &"":
				origin_rect = you_rect
			else:
				rects[you_key] = you_rect
		if not walked.is_empty():
			walked.append(you_rect)


	# The arrows: out of the middle of a COVER's right edge, into the middle of the
	# next one's left — so the head points at the game itself, not at its name.
	var segments: Array = []
	# The colours each segment is drawn in, one entry per segment: [] for the
	# map's own ink, else the colour it is drawn in (the ranked map's road in).
	var seg_colors: Array = []
	var frame_colors: Dictionary = cfg.get("frame_colors", {})
	var stubs: Dictionary = cfg.get("stubs", {})
	# The road you walked, stop to stop, in the full map's path-taken green.
	for k in range(walked.size() - 1):
		var ra: Rect2 = walked[k]
		var rb: Rect2 = walked[k + 1]
		var into: Rect2 = you_cover(rb, cap_h) if k == walked.size() - 2 else cover_rect(rb, cap_h)
		segments.append([
			Vector2(cover_rect(ra, cap_h).end.x, cover_mid_y(ra, cap_h)),
			Vector2(into.position.x, cover_mid_y(rb, cap_h)), false, ""])
		seg_colors.append([WALKED_ON_PAPER])
	if origin != &"":
		for id in layers[0]:
			var sid := StringName(id)
			var rb: Rect2 = rects[node_key(0, sid)]
			segments.append([
				Vector2(token_right(origin_rect, cap_h), cover_mid_y(origin_rect, cap_h)),
				Vector2(cover_rect(rb, cap_h).position.x, cover_mid_y(rb, cap_h)),
				RunGraph.is_rift_game(sid),
				"stub" if stubs.has(sid) else "",
			])
			seg_colors.append([frame_colors[sid]] if frame_colors.has(sid) else [])
	for e in edges:
		var to_id := StringName(e.get("to", ""))
		var a: String = node_key(int(e.get("from_depth", 0)), StringName(e.get("from", "")))
		var b: String = node_key(int(e.get("to_depth", 0)), to_id)
		if rects.has(a) and rects.has(b):
			var ra: Rect2 = rects[a]
			var rb: Rect2 = rects[b]
			# The third entry flags a step THROUGH A RIFT (either end a rift game),
			# drawn in the rift's own dashed line rather than as an influence.
			# Out of your round token (the game you stand on, not a preview's), the
			# road starts at the ring, not at the corner of the square it sits in.
			var from_x: float = cover_rect(ra, cap_h).end.x
			if int(e.get("from_depth", 0)) == 0 and not bool(cfg.get("preview", false)) \
					and StringName(e.get("from", "")) == StringName(cfg.get("current", &"")):
				from_x = token_right(ra, cap_h)
			segments.append([
				Vector2(from_x, cover_mid_y(ra, cap_h)),
				Vector2(cover_rect(rb, cap_h).position.x, cover_mid_y(rb, cap_h)),
				RunGraph.is_rift_game(StringName(e.get("from", ""))) or RunGraph.is_rift_game(to_id),
			])
			seg_colors.append([])
	# POSSIBLE RIFT KEY ROADS (`key_rifts`, owner 5 Nov 2026): from a game on the
	# route where a key would deal a rift card, a dashed gold line to each game two
	# steps on that rift would lead to. The rift game itself is not drawn — which
	# one a key deals is rolled when the offering is, so the map can promise the
	# road but not the game on it.
	var key_rifts: Dictionary = cfg.get("key_rifts", {})
	for from_id in key_rifts:
		var at: int = -1
		for i in range(layers.size()):
			if (layers[i] as Array).has(from_id):
				at = i
				break
		if at < 0:
			continue
		var ra_key: String = node_key(at, StringName(from_id))
		for dest in key_rifts[from_id]:
			var rb_key: String = node_key(at + 2, StringName(dest))
			if rects.has(ra_key) and rects.has(rb_key):
				var ra: Rect2 = rects[ra_key]
				var rb: Rect2 = rects[rb_key]
				# Below the influence arrow's line, so the two never sit on top
				# of each other: a quarter of the cover further down.
				var dy_a: float = (ra.size.y - cap_h) * 0.25
				var dy_b: float = (rb.size.y - cap_h) * 0.25
				segments.append([
					Vector2(cover_rect(ra, cap_h).end.x, cover_mid_y(ra, cap_h) + dy_a),
					Vector2(cover_rect(rb, cap_h).position.x, cover_mid_y(rb, cap_h) + dy_b),
					false, "key"])
				seg_colors.append([])
	# NO ARROW THROUGH A BOX (the owner, 15 Nov 2026: Crawl's key road to Angband
	# was drawn straight through Diablo, the game between them). Each line that
	# would cross a box it does not start or end at is bent through the nearest
	# gap in that column instead (`route_around`), and carries the bend as its
	# points. Your token is a box like any other here.
	var in_the_way: Dictionary = rects
	if origin != &"" or not talls.is_empty():
		in_the_way = rects.duplicate()
		in_the_way.merge(talls, true)
		if origin != &"":
			in_the_way[node_key(-1, origin)] = origin_rect
	var in_columns: Dictionary = columns_of(in_the_way)
	for seg in segments:
		var pts: PackedVector2Array = route_through(seg[0], seg[1], in_columns)
		if pts.size() > 2:
			while (seg as Array).size() < 4:
				(seg as Array).append("")
			(seg as Array).append(pts)
	canvas.segments = segments
	canvas.seg_colors = seg_colors
	canvas.arrow_size = 9.0 * clampf(box.y / BOX.y, 0.6, 1.0)
	canvas.custom_minimum_size = stage + Vector2(pad, pad) * 2.0 + Vector2(back_x, header)
	canvas.back_x = back_x
	canvas.over_y = stage.y - band
	# MEASURED, NOT DRAWN: where every arrow would run, with no box or label built
	# (RunMapModal._unbend tries its zooms on this).
	if bool(cfg.get("measure", false)):
		return canvas

	var box_cfg: Dictionary = cfg.duplicate()
	box_cfg["caption_h"] = cap_h

	# THE COLUMN HEADS: "step 1", "step 2"… counted from where you stand, so the
	# number over the Amulet is the distance every card quotes. Column 0 is where
	# you stand (your game, or your token ahead of a preview) and has no step; a
	# preview's considered game is column 1 either way, so the step IS the column.
	for c in range(1, cols):
		var step: int = c
		var head := Label.new()
		head.name = "StepHead%d" % step
		head.text = "step %d" % step
		head.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		head.add_theme_color_override("font_color", CAPTION_BG)
		var chip := UITheme.flat(Color(INK, 0.9), 3, 0)
		chip.content_margin_left = 6
		chip.content_margin_right = 6
		head.add_theme_stylebox_override("normal", chip)
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var cx: float = top_left.x + c * step_x + box.x * 0.5
		canvas.add_child(head)
		# Shrunk to its text and centred on the column.
		head.size = head.get_combined_minimum_size()
		head.position = Vector2(cx - head.size.x * 0.5, pad + (0.0 if long and c == off else band_top))

	# The stops behind you: "game N" over each column, then its games.
	var past_heads: Dictionary = {}
	for pb in past_boxes:
		var n_step: int = int(pb[3])
		if n_step > past.size() or past_heads.has(n_step):
			continue
		past_heads[n_step] = true
		var ph := Label.new()
		ph.name = "PastHead%d" % n_step
		ph.text = "game %d" % n_step
		ph.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		ph.add_theme_color_override("font_color", PAPER)
		var pchip := UITheme.flat(Color(WALKED_ON_PAPER, 0.9), 3, 0)
		pchip.content_margin_left = 6
		pchip.content_margin_right = 6
		ph.add_theme_stylebox_override("normal", pchip)
		ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		canvas.add_child(ph)
		ph.size = ph.get_combined_minimum_size()
		ph.position = Vector2((pb[1] as Rect2).get_center().x - ph.size.x * 0.5, pad + band_top)
	for pb in past_boxes:
		canvas.add_child(past_box(StringName(pb[0]), pb[1], bool(pb[2]), int(pb[3]), box_cfg))
	if origin != &"":
		canvas.add_child(origin_token(origin, origin_rect, box_cfg))

	# The boxes on top of the arrows — and the shop markers on top of the boxes,
	# all of them last: a marker straddles its box's top edge, and drawn with its
	# own box it would sit under the next box down a crowded column.
	var seen: Dictionary = {}      # id -> the depth it was FIRST met at
	var markers: Array = []
	for i in range(layers.size()):
		for id in layers[i]:
			var sid := StringName(id)
			var revisit: bool = seen.has(sid)
			if not revisit:
				seen[sid] = i
			var rect: Rect2 = rects[node_key(i, sid)]
			if is_more(sid):
				canvas.add_child(more_box(box_cfg, tucked.get(sid, {}),
					talls.get(node_key(i, sid), rect), i, rect.size.y))
				continue
			canvas.add_child(node_box(box_cfg, sid, rect, i, revisit))
			var marker: Control = shop_marker(sid, cover_rect(rect, cap_h))
			if marker != null:
				markers.append(marker)
			if not revisit and key_rifts.has(sid):
				markers.append(key_marker(sid, key_rifts[sid], cover_rect(rect, cap_h)))
			if i == 0 and stubs.has(sid) and String(stubs[sid]) != "":
				markers.append(stub_chip(String(stubs[sid]), cover_rect(rect, cap_h),
					frame_colors.get(sid, INK)))
	for m in markers:
		canvas.add_child(m)
	return canvas

# --- the tuck: a crowded crossing folded into bundles -------------------------
#
# THE OWNER'S RULE (14 Dec 2026): a column is only capped when it has to be — when
# one game X reaches one specific game Y two steps on THROUGH MORE THAN
# `THROUGH_LIMIT` different games (at 0, the default: through two or more, and
# then all of them). The ones past the limit are folded into a
# BUNDLE of their own, one per X and Y, named "X to Y", whose hover lists them; the
# road from X to Y through them runs through it. ONLY a game with one road in and one road out is
# ever folded, so every game that ties the map together stays on it, even when that
# leaves more than the limit. (A one-path game is never the only way to anything
# else, so nothing on the map is left hanging; `_safe_to_tuck` checks anyway.)
# 0: EVERY pair with two or more one-road games between them is bundled (the
# owner, 14 Dec 2026: "only connections with exact shares should be bundled").
const THROUGH_LIMIT := 0
const MORE_PREFIX := "__more_"

static func is_more(id: StringName) -> bool:
	return String(id).begins_with(MORE_PREFIX)

# `data` with the crowded crossings folded: {layers, edges, tucked}, where tucked
# is bundle id -> {from, to, games: [ids]}. A folded game has one road in and one
# out, so it belongs to exactly one bundle.
static func tuck(data: Dictionary, limit: int) -> Dictionary:
	var layers: Array = data.get("layers", [])
	var edges: Array = data.get("edges", [])
	if limit < 0 or layers.size() < 3:
		return data
	var ins: Dictionary = {}      # "d|id" -> {from id: true}
	var outs: Dictionary = {}
	for e in edges:
		var fk: String = node_key(int(e.get("from_depth", 0)), StringName(e.get("from", "")))
		var tk: String = node_key(int(e.get("to_depth", 0)), StringName(e.get("to", "")))
		if not outs.has(fk):
			outs[fk] = {}
		outs[fk][StringName(e.get("to", ""))] = true
		if not ins.has(tk):
			ins[tk] = {}
		ins[tk][StringName(e.get("from", ""))] = true
	var hidden: Dictionary = {}   # "d|id" -> its bundle's id
	for d in range(1, layers.size() - 1):
		# Who goes from A to C through which games in this column.
		var pairs: Dictionary = {}
		for id in layers[d]:
			var k: String = node_key(d, StringName(id))
			for a in ins.get(k, {}):
				for c in outs.get(k, {}):
					var pk: String = "%s:%s" % [a, c]
					if not pairs.has(pk):
						pairs[pk] = []
					(pairs[pk] as Array).append(StringName(id))
		var keys: Array = pairs.keys()
		keys.sort_custom(func(x, y): return (pairs[x] as Array).size() > (pairs[y] as Array).size())
		for pk in keys:
			var through: Array = pairs[pk]
			if through.size() <= maxi(limit, 1):
				break
			var shown: Array = through.filter(func(b): return not hidden.has(node_key(d, b)))
			# ONLY ONE-PATH GAMES ARE FOLDED (the owner, 14 Dec 2026): one road in and
			# one road out. A game with more stays on the map even past the limit.
			# The name sets the order, so the same map folds the same way.
			var foldable: Array = shown.filter(func(b): return _paths(ins, outs, d, b) == 1)
			foldable.sort_custom(func(x, y): return String(x) < String(y))
			# A LIMIT OF 0 BUNDLES EVERY CONNECTION: all of a pair's one-path games,
			# whenever there are two or more of them (a bundle of one is just a game).
			if limit == 0 and foldable.size() < 2:
				continue
			var over: int = foldable.size() if limit == 0 else shown.size() - limit
			for b in foldable:
				if over <= 0:
					break
				# At 0 the bundle itself carries the road, so folding all of them
				# strands nothing.
				if limit == 0 or _safe_to_tuck(ins, outs, hidden, layers, d, b):
					hidden[node_key(d, b)] = StringName("%s%d:%s" % [MORE_PREFIX, d, pk])
					over -= 1
	if hidden.is_empty():
		return data
	var new_layers: Array = []
	var tucked: Dictionary = {}
	for d in range(layers.size()):
		var keep: Array = []
		for id in layers[d]:
			var k: String = node_key(d, StringName(id))
			if hidden.has(k):
				var bundle: StringName = hidden[k]
				if not tucked.has(bundle):
					tucked[bundle] = {
						"from": (ins.get(k, {}) as Dictionary).keys()[0],
						"to": (outs.get(k, {}) as Dictionary).keys()[0],
						"games": [],
					}
					keep.append(bundle)
				(tucked[bundle]["games"] as Array).append(StringName(id))
			else:
				keep.append(id)
		new_layers.append(keep)
	var new_edges: Array = []
	var seen: Dictionary = {}
	for e in edges:
		var fd: int = int(e.get("from_depth", 0))
		var td: int = int(e.get("to_depth", 0))
		var f: StringName = StringName(e.get("from", ""))
		var t: StringName = StringName(e.get("to", ""))
		if hidden.has(node_key(fd, f)):
			f = hidden[node_key(fd, f)]
		if hidden.has(node_key(td, t)):
			t = hidden[node_key(td, t)]
		var ne: Dictionary = {"from": f, "to": t, "from_depth": fd, "to_depth": td}
		var rk: String = road_key(ne)
		if not seen.has(rk):
			seen[rk] = true
			new_edges.append(ne)
	return {"layers": new_layers, "edges": new_edges, "tucked": tucked}

static func _paths(ins: Dictionary, outs: Dictionary, d: int, id: StringName) -> int:
	var k: String = node_key(d, id)
	return (ins.get(k, {}) as Dictionary).size() * (outs.get(k, {}) as Dictionary).size()

# Folding `b` leaves every game beside it another shown game in b's column to come
# from or go to.
static func _safe_to_tuck(ins: Dictionary, outs: Dictionary, hidden: Dictionary,
		layers: Array, d: int, b: StringName) -> bool:
	var k: String = node_key(d, b)
	for a in ins.get(k, {}):
		var other: bool = false
		for c in outs.get(node_key(d - 1, StringName(a)), {}):
			if StringName(c) != b and not hidden.has(node_key(d, StringName(c))):
				other = true
				break
		if not other:
			return false
	for c in outs.get(k, {}):
		var other: bool = false
		for a in ins.get(node_key(d + 1, StringName(c)), {}):
			if StringName(a) != b and not hidden.has(node_key(d, StringName(a))):
				other = true
				break
		if not other:
			return false
	return true

# A BUNDLE standing in a column for its folded games (the owner, 14 Dec 2026): a
# box like any game's, whose cover FLICKERS through the covers of the games in it,
# drawn as the top card of a small stack, with "X to Y" on its chip and the count
# on its corner. Clicked, it opens a little page of every game in it, each of
# which opens that game's card as a box on the map does.
const BUNDLE_FLICKER := 0.8     # seconds each cover shows

# `rect` is the bundle's whole rect, its title included; `box_h` a game box's
# height, which its stack keeps so the arrows meet it where they meet any cover.
static func more_box(cfg: Dictionary, bundle: Dictionary, rect: Rect2, depth: int,
		box_h: float = -1.0) -> Control:
	if box_h < 0.0:
		box_h = rect.size.y
	var box := Bundle.new()
	box.name = "Bundle"
	box.bundle = bundle
	box.depth = depth
	box.on_node = cfg.get("on_node", Callable())
	box.position = rect.position
	box.size = rect.size
	box.custom_minimum_size = rect.size
	box.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var games: Array = bundle.get("games", [])
	box.tooltip_text = "%s: %d more ways through — click to see them all." % [
		Bundle.title(bundle), games.size()]
	var cap_h: float = float(cfg.get("caption_h", 0.0))
	var art_rect := Rect2(Vector2.ZERO, Vector2(rect.size.x, maxf(8.0, box_h - cap_h - 2.0)))
	# The stack: two cards peeking out behind the top one, up and to the right,
	# the top one a whole cover like any game's, at the same place.
	var step := Vector2(4.0, -4.0)
	var cover: Rect2 = cover_rect(Rect2(Vector2.ZERO, Vector2(rect.size.x, box_h)), cap_h)
	var top_h: float = cover.size.y - 8.0
	var top := Rect2(cover.position + Vector2(0.0, 8.0), Vector2(top_h * COVER_ASPECT, top_h))
	for i in [2, 1]:
		var back := Panel.new()
		back.position = top.position + step * i
		back.size = top.size
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		back.add_theme_stylebox_override("panel", UITheme.flat(
			Color(INK, 0.55 if i == 2 else 0.8), 5, 0, 2, Color(INK, 0.9)))
		box.add_child(back)
	var frame := Panel.new()
	frame.name = "Frame"
	frame.position = top.position
	frame.size = top.size
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", UITheme.flat(INK, 5, 0, 2, INK))
	box.add_child(frame)
	var art := TextureRect.new()
	art.name = "Cover"
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_SCALE
	art.position = top.position + Vector2(2, 2)
	art.size = top.size - Vector2(4, 4)
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(art)
	box.art = art
	# The count, big enough to read at a glance (the owner, 14 Dec 2026): a gold
	# number on a dark pill, larger than the ⚔ / ⛓ badges a game's cover carries.
	var count: Label = _badge("+%d" % games.size(), true, 2)
	count.name = "Count"
	count.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
	var pill := UITheme.flat(Color(UITheme.WELL, 0.92), 4, 0)
	pill.content_margin_left = 5
	pill.content_margin_right = 5
	count.add_theme_stylebox_override("normal", pill)
	# Centred on the top card's TOP-RIGHT corner, half off it (the owner, 15 Dec
	# 2026), so the cover under it shows whole.
	# A fixed size from its text, so the centre holds once the theme's font lands
	# (a Label's measured size changes when it enters the tree).
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	count.custom_minimum_size = Vector2(12.0 + 8.0 * count.text.length(), 24.0)
	count.size = count.custom_minimum_size
	count.position = Vector2(top.end.x, top.position.y) - count.size * 0.5
	size_mark(count, top.size.x, count.size * 0.5)
	box.add_child(count)
	box.show_cover(0)
	return box

class Bundle extends Panel:
	var bundle: Dictionary = {}
	var depth: int = 0
	var on_node: Callable = Callable()
	var art: TextureRect
	var _at: int = 0
	var _covers: Dictionary = {}    # index -> cropped texture, made on first show
	var _clock: float = 0.0
	var page: Window = null

	static func title(b: Dictionary) -> String:
		return "%s to %s" % [RouteLadder.node_name(StringName(b.get("from", ""))),
			RouteLadder.node_name(StringName(b.get("to", "")))]

	func games() -> Array:
		return bundle.get("games", [])

	# Show the i-th game's cover (wrapping), cut to the frame like any box's.
	func show_cover(i: int) -> void:
		var list: Array = games()
		if list.is_empty() or art == null:
			return
		_at = posmod(i, list.size())
		if not _covers.has(_at):
			var game: GameData = GameLoop2.game_at(StringName(list[_at]))
			_covers[_at] = RouteLadder.cover_crop(game.cover_image, art.size) \
				if game != null and game.cover_image != null else null
		art.texture = _covers[_at]
		tooltip_text = "%s: %d more ways through — click to see them all.\nNow showing: %s" % [
			title(bundle), list.size(), RouteLadder.node_name(StringName(list[_at]))]

	func shown_index() -> int:
		return _at

	func _process(delta: float) -> void:
		_clock += delta
		if _clock >= RouteLadder.BUNDLE_FLICKER:
			_clock = 0.0
			show_cover(_at + 1)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			open_page()

	# THE LITTLE PAGE: every game in the bundle as a cover and its name, in a grid.
	# A click on one closes the page and opens that game's card.
	func open_page() -> Window:
		close_page()
		var pop := PopupPanel.new()
		pop.name = "BundlePage"
		pop.add_theme_stylebox_override("panel", UITheme.flat(RouteLadder.PAPER, 8, 12, 2, RouteLadder.INK))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", UITheme.GAP_SNUG)
		pop.add_child(v)
		var head := Label.new()
		head.text = title(bundle)
		head.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
		head.add_theme_color_override("font_color", RouteLadder.INK)
		v.add_child(head)
		var sub := Label.new()
		sub.text = "%d more ways through this step" % games().size()
		sub.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		sub.add_theme_color_override("font_color", Color(RouteLadder.INK, 0.75))
		v.add_child(sub)
		var grid := GridContainer.new()
		grid.columns = mini(5, maxi(1, games().size()))
		grid.add_theme_constant_override("h_separation", UITheme.GAP_SNUG)
		grid.add_theme_constant_override("v_separation", UITheme.GAP_SNUG)
		v.add_child(grid)
		for id in games():
			grid.add_child(_tile(StringName(id), pop))
		add_child(pop)
		page = pop
		var want: Vector2 = pop.get_contents_minimum_size()
		var view: Rect2 = get_viewport().get_visible_rect()
		var at: Vector2 = global_position + Vector2(size.x + 8.0, 0.0)
		if at.x + want.x > view.end.x:
			at.x = global_position.x - want.x - 8.0
		at.x = clampf(at.x, view.position.x, maxf(view.position.x, view.end.x - want.x))
		at.y = clampf(at.y, view.position.y, maxf(view.position.y, view.end.y - want.y))
		pop.popup(Rect2i(Vector2i(at), Vector2i(want)))
		return pop

	func close_page() -> void:
		if page != null and is_instance_valid(page):
			page.queue_free()
		page = null

	func _tile(id: StringName, pop: Window) -> Control:
		var b := Button.new()
		b.name = "Game_%s" % id
		b.flat = true
		b.custom_minimum_size = Vector2(96, 0)
		b.tooltip_text = "%s — click for the details." % RouteLadder.node_name(id)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var col := VBoxContainer.new()
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_theme_constant_override("separation", UITheme.GAP_HAIR)
		col.set_anchors_preset(Control.PRESET_FULL_RECT)
		b.add_child(col)
		var cover := TextureRect.new()
		cover.custom_minimum_size = Vector2(96, 72)
		cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		cover.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var game: GameData = GameLoop2.game_at(id)
		cover.texture = game.cover_image if game != null else null
		col.add_child(cover)
		var name_l := Label.new()
		name_l.text = RouteLadder.node_name(id)
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.clip_text = true
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_l.custom_minimum_size = Vector2(96, 0)
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_l.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		name_l.add_theme_color_override("font_color", RouteLadder.INK)
		col.add_child(name_l)
		b.custom_minimum_size.y = 72 + 4 + 18
		b.pressed.connect(func():
			pop.hide()
			close_page()
			if on_node.is_valid():
				on_node.call(id, depth))
		return b

# One edge's identity, for merging edges without doubling them.
static func road_key(e: Dictionary) -> String:
	return "%s|%d>%s" % [e.get("from", ""), int(e.get("from_depth", 0)), e.get("to", "")]

# The chip over a first-column cover whose road is not drawn ("+2"), in its
# road's colour, straddling the cover's top edge like the shop marker.
static func stub_chip(text: String, rect: Rect2, color: Color) -> Control:
	var chip := Label.new()
	chip.name = "StubChip"
	chip.text = text
	chip.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	chip.add_theme_color_override("font_color", Color.WHITE)
	var sb := UITheme.flat(color, 3, 0)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	chip.add_theme_stylebox_override("normal", sb)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.position = Vector2(rect.position.x + MARKER_INSET, rect.position.y - MARKER_H * 0.6)
	size_mark(chip, rect.size.x, Vector2(0.0, MARKER_H * 0.6))
	return chip

# THE ROAD FROM `a` TO `b` THAT TOUCHES NO BOX between them: [a, b] when the
# straight line is clear, else bent through the free gap nearest the line in each
# column it would cross — one point at the column's left and one at its right, so
# the line runs level through the gap. `rects` is every box ("depth|id" -> Rect2);
# the two the line joins are the ones its ends sit on and are not in its way.
# Public and static so a test can hold a route to it.
const ROUTE_CLEAR := 4.0

static func route_around(a: Vector2, b: Vector2, rects: Dictionary) -> PackedVector2Array:
	return route_through(a, b, columns_of(rects))

# The boxes sorted into their columns once, for every arrow of a map: depth ->
# {rects, left, right, free}. Worked out per arrow, a Dash's 177 arrows past 177
# boxes did it 177 times over.
static func columns_of(rects: Dictionary) -> Dictionary:
	var columns: Dictionary = {}
	for k in rects:
		var r: Rect2 = rects[k]
		var depth: int = int(String(k).get_slice("|", 0))
		if not columns.has(depth):
			columns[depth] = {"rects": [], "left": INF, "right": -INF}
		var col: Dictionary = columns[depth]
		(col["rects"] as Array).append(r)
		col["left"] = minf(col["left"], r.position.x)
		col["right"] = maxf(col["right"], r.end.x)
	for depth in columns:
		columns[depth]["free"] = _free_stretches(columns[depth]["rects"])
	return columns

static func route_through(a: Vector2, b: Vector2, columns: Dictionary) -> PackedVector2Array:
	var direct := PackedVector2Array([a, b])
	var hit: Dictionary = {}           # depths the straight line crosses a box in
	var x0: float = minf(a.x, b.x)
	var x1: float = maxf(a.x, b.x)
	for depth in columns:
		var col: Dictionary = columns[depth]
		if float(col["left"]) > x1 or float(col["right"]) < x0:
			continue
		for r: Rect2 in col["rects"]:
			if r.position.x > x1 or r.end.x < x0:
				continue
			# The boxes the line starts and ends at are its own.
			if r.grow(1.0).has_point(a) or r.grow(1.0).has_point(b):
				continue
			if _segment_hits_rect(a, b, r.grow(ROUTE_CLEAR)):
				hit[depth] = true
				break
	if hit.is_empty():
		return direct
	var depths: Array = hit.keys()
	depths.sort()
	if b.x < a.x:
		depths.reverse()
	var out := PackedVector2Array([a])
	for depth in depths:
		var left: float = columns[depth]["left"]
		var right: float = columns[depth]["right"]
		var mid_x: float = (left + right) * 0.5
		var t: float = 0.0 if is_equal_approx(b.x, a.x) else clampf((mid_x - a.x) / (b.x - a.x), 0.0, 1.0)
		var want: float = lerpf(a.y, b.y, t)
		var y: float = _nearest_gap(columns[depth]["free"], want)
		var first: float = left - ROUTE_CLEAR * 2.0 if b.x >= a.x else right + ROUTE_CLEAR * 2.0
		var last: float = right + ROUTE_CLEAR * 2.0 if b.x >= a.x else left - ROUTE_CLEAR * 2.0
		out.append(Vector2(first, y))
		out.append(Vector2(last, y))
	out.append(b)
	return out

# The free stretches of one column, [from y, to y]: above the first box, between
# each pair, below the last.
static func _free_stretches(col: Array) -> Array:
	var spans: Array = []
	for r in col:
		spans.append([(r as Rect2).position.y - ROUTE_CLEAR, (r as Rect2).end.y + ROUTE_CLEAR])
	spans.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
	var free: Array = [[-INF, float(spans[0][0])]]
	var reach: float = float(spans[0][1])
	for i in range(1, spans.size()):
		if float(spans[i][0]) > reach:
			free.append([reach, float(spans[i][0])])
		reach = maxf(reach, float(spans[i][1]))
	free.append([reach, INF])
	return free

# The y nearest `want` that runs clear between the boxes of one column: inside a
# gap between two of them, or above the first, or below the last.
static func _nearest_gap(free: Array, want: float) -> float:
	var best: float = want
	var best_d: float = INF
	for f in free:
		var lo: float = float(f[0])
		var hi: float = float(f[1])
		# The middle of a bounded gap; the edge plus a clearance for the open ends.
		var y: float
		if is_inf(lo):
			y = minf(want, hi - ROUTE_CLEAR * 2.0)
		elif is_inf(hi):
			y = maxf(want, lo + ROUTE_CLEAR * 2.0)
		else:
			y = clampf(want, lo + ROUTE_CLEAR, hi - ROUTE_CLEAR) if hi - lo > ROUTE_CLEAR * 2.0 \
				else (lo + hi) * 0.5
		var d: float = absf(y - want)
		if d < best_d:
			best_d = d
			best = y
	return best

# Whether the segment a→b passes through `r` (Liang–Barsky clip).
static func _segment_hits_rect(a: Vector2, b: Vector2, r: Rect2) -> bool:
	var d: Vector2 = b - a
	var t0: float = 0.0
	var t1: float = 1.0
	var p := [-d.x, d.x, -d.y, d.y]
	var q := [a.x - r.position.x, r.end.x - a.x, a.y - r.position.y, r.end.y - a.y]
	for i in 4:
		if is_zero_approx(float(p[i])):
			if float(q[i]) < 0.0:
				return false
			continue
		var t: float = float(q[i]) / float(p[i])
		if float(p[i]) < 0.0:
			t0 = maxf(t0, t)
		else:
			t1 = minf(t1, t)
		if t0 > t1:
			return false
	return true

# THE ORDER WITHIN EACH COLUMN, chosen to cross as few arrows as the DAG allows:
# a few sweeps of the barycentre heuristic, each column sorted by the mean slot of
# the games it links to in the column before (sweeping right) or after (sweeping
# left). With the boxes spread and nudged, an unsorted column was spaghetti; this
# is what keeps a game's road level with the games it leads to.
static func order_layers(layers: Array, edges: Array) -> Array:
	var out: Array = []
	for l in layers:
		out.append((l as Array).duplicate())
	for sweep in 4:
		var right: bool = sweep % 2 == 0
		var span: Array = range(1, out.size()) if right else range(out.size() - 2, -1, -1)
		for i in span:
			var ref: Array = out[i - 1 if right else i + 1]
			var pos: Dictionary = {}
			for k in ref.size():
				pos[String(ref[k])] = k
			var score: Dictionary = {}
			for k in (out[i] as Array).size():
				var id := String(out[i][k])
				var sum := 0.0
				var n := 0
				for e in edges:
					var other: String = ""
					if right and int(e.get("to_depth", -1)) == i and String(e.get("to", "")) == id:
						other = String(e.get("from", ""))
					elif not right and int(e.get("from_depth", -1)) == i and String(e.get("from", "")) == id:
						other = String(e.get("to", ""))
					if other != "" and pos.has(other):
						sum += float(pos[other])
						n += 1
				score[id] = sum / n if n > 0 else float(k)
			(out[i] as Array).sort_custom(func(x, y): return score[String(x)] < score[String(y)])
	return out

# A box's nudge off its slot, in -1..1: a hash of the box, so the same route is
# drawn the same way every time the map opens, rather than reshuffling. Public
# because the stream overlay's map (ObsCompanion._route) nudges by the same
# numbers, so the map on stream and the map in the game are the same picture.
static func jitter(key: String, salt: int) -> float:
	return float(absi(hash("%s#%d" % [key, salt])) % 10000) / 10000.0 * 2.0 - 1.0

# ---------------------------------------------------------------------------
# The shop marker — a badge on the box's top-right corner
#
# A SHOP THE PLAYER OPENED (§19.10) as a small pill STRADDLING the cover's
# top-right corner, half over the edge, the way a count sits on an app icon. Only
# on a game with a shop: it is a reason to route back, and the one thing about a
# node the road should say at a glance. It was the node KIND's mark on every box
# until §19.10 retired the kinds. Read off the BOX's id, never the game played
# there, so a transmuted spot keeps its shop.
# ---------------------------------------------------------------------------

const MARKER_H := 16.0
const MARKER_INSET := 3.0      # in from the box's right edge

# MARKS GROW AND SHRINK WITH THE COVER THEY SIT ON (the owner, 15 Dec 2026:
# "size them properly on zooms"). The 🏆, a bundle's +N, the ⚔ / ⛓ badge, the
# shop and key pills and a stub's chip were a fixed size, so zoomed out they
# covered most of a small cover and zoomed in they were specks on a big one.
# Each keeps its font from UITheme's scale and is SCALED as a node, by the
# cover's width against a cover at the natural size, within a floor that keeps
# it legible and a ceiling that keeps it a mark.
const MARK_SCALE_MIN := 0.6
const MARK_SCALE_MAX := 1.35

static func natural_cover_w() -> float:
	return minf(BOX.x, (BOX.y - 2.0) * COVER_ASPECT) * COVER_SCALE

static func mark_scale(cover_w: float) -> float:
	return clampf(cover_w / natural_cover_w(), MARK_SCALE_MIN, MARK_SCALE_MAX)

# Scale `mark` for a cover `cover_w` wide, about `pivot` (in the mark's own
# space): its centre for a mark centred on a corner or an edge, so it stays
# there; its top-left for one tucked into a corner.
static func size_mark(mark: Control, cover_w: float, pivot: Vector2) -> void:
	var k: float = mark_scale(cover_w)
	mark.pivot_offset = pivot
	mark.scale = Vector2(k, k)
const SHOP_MARK := "🛒"

const KEY_MARK := "🗝"

# The 🗝 on a box's top-LEFT corner (the shop's is the right): a Rift Key spent
# here would deal a rift card to each of `dests`.
static func key_marker(id: StringName, dests: Array, rect: Rect2) -> Control:
	var w: float = MARKER_H + 6.0
	var pill := Panel.new()
	pill.name = "KeyMarker"
	pill.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.WELL, 0.95),
		int(MARKER_H * 0.5), 0, 1, UITheme.GOLD))
	pill.size = Vector2(w, MARKER_H)
	pill.position = Vector2(rect.position.x + MARKER_INSET, rect.position.y - MARKER_H * 0.5)
	var names: Array = []
	for d in dests:
		names.append(node_name(StringName(d)))
	pill.tooltip_text = "With a Rift Key: a rift from %s leads on to %s." % [
		node_name(id), " or ".join(PackedStringArray(names))]
	pill.mouse_filter = Control.MOUSE_FILTER_PASS
	var mark := Label.new()
	mark.text = KEY_MARK
	mark.set_anchors_preset(Control.PRESET_FULL_RECT)
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mark.add_theme_font_size_override("font_size", int(MARKER_H * 0.7))
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(mark)
	size_mark(pill, rect.size.x, pill.size * 0.5)
	return pill

# The marker for `id`, or null when no shop stands there.
static func shop_marker(id: StringName, rect: Rect2) -> Control:
	if not ShopSystem.is_shop(id):
		return null
	var w: float = MARKER_H + 6.0
	var pill := Panel.new()
	pill.name = "ShopMarker"
	pill.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.WELL, 0.95),
		int(MARKER_H * 0.5), 0, 1, UITheme.SHOP_GREEN))
	pill.size = Vector2(w, MARKER_H)
	pill.position = Vector2(rect.end.x - w - MARKER_INSET, rect.position.y - MARKER_H * 0.5)
	pill.tooltip_text = ShopSystem.headline(id)
	pill.mouse_filter = Control.MOUSE_FILTER_PASS
	var mark := Label.new()
	mark.name = "ShopMark"
	mark.text = SHOP_MARK
	mark.set_anchors_preset(Control.PRESET_FULL_RECT)
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mark.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
	mark.add_theme_color_override("font_color", UITheme.SHOP_GREEN)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(mark)
	size_mark(pill, rect.size.x, pill.size * 0.5)
	return pill

# ---------------------------------------------------------------------------
# The box
# ---------------------------------------------------------------------------

# One node = the game's cover filling a box, its name along the bottom on a fade
# in the box's ROLE colour, and — on a wide box — what you have done there and
# how many ways on it has, in the top-right corner.
#
# `depth` is the box's column and `revisit` says this game already had a box
# further left (see node_key).
static func node_box(cfg: Dictionary, id: StringName, rect: Rect2, depth: int,
		revisit: bool = false) -> Control:
	var current: StringName = cfg.get("current", &"")
	var amulet: StringName = cfg.get("amulet", &"")
	var choice_ids: Dictionary = cfg.get("choice_ids", {})
	var preview: bool = bool(cfg.get("preview", false))
	var on_node: Callable = cfg.get("on_node", Callable())
	var cap_h: float = float(cfg.get("caption_h", 0.0))

	var is_current: bool = id == current and depth == 0
	var is_amulet: bool = id == amulet
	# On a preview the first box is the game being CONSIDERED: it wears the offer's
	# ember, as it does on the card that opened the map.
	var is_choice: bool = (choice_ids.has(id) or (preview and is_current)) and not is_amulet
	var is_visited: bool = not preview and GameState.visited_games.has(id) and not is_current
	# ON THE WAY HOME (Fracture 10) a node walked before the turnaround holds a
	# game you have NOT played — the Collapse transmuted it (§7.3, "every node you
	# played now holds a game you haven't") — so it is not dimmed as been-there.
	# Dimmed again once you play what stands on it now.
	if is_visited and GameState.carrying_amulet:
		var now: GameData = GameLoop2.game_at(id)
		is_visited = now != null and GameState.has_played_game(now.id)
	# The goal is never dimmed: on the way home it is the START, which you have
	# been to by definition, and it is where the road is going.
	if is_amulet:
		is_visited = false
	# Standing on it (not a preview): your token, not the cover.
	var is_you: bool = is_current and not preview

	# The cover's frame, in the box's ROLE colour: you are green, the Amulet gold,
	# an offer ember, a rift game the rift's colour, everything else the paper's ink.
	var border: Color = INK
	var border_w: int = 2
	if is_you:
		border = UITheme.SUCCESS
		border_w = 4
	elif is_amulet:
		border = UITheme.GOLD
		border_w = 4
	elif is_choice:
		border = UITheme.ACCENT
		border_w = 4
	elif RunGraph.is_rift_game(id):
		border = UITheme.RIFT
		border_w = 3
	# The ranked map marks the offered game whose road is drawn, and plain-inks the
	# rest. A rift game keeps its rift colour either way.
	var frame_colors: Dictionary = cfg.get("frame_colors", {})
	if depth == 0 and frame_colors.has(id) and not is_you and not RunGraph.is_rift_game(id):
		border = frame_colors[id]
		border_w = 4 if border != INK else 2
	if is_visited or (revisit and not is_amulet):
		border = border.lerp(PAPER, 0.5)

	# A Panel, NOT a PanelContainer: the box owns its size and nothing in it may
	# grow it over the box below. It draws nothing itself — the cover's frame and
	# the name chip under it are its children — and it is the thing clicked.
	var panel := Panel.new()
	panel.set_meta("route_key", node_key(depth, id))
	panel.position = rect.position
	panel.custom_minimum_size = rect.size
	panel.size = rect.size
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	# Every box can be a way IN to its game, when the caller wants one: click it
	# and the map opens a card on that game. The Amulet included — it is a game on
	# the road like any other, and the box that ends the run is the one most worth
	# reading before you commit to walking towards it.
	var name_text: String = node_name(id)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	if on_node.is_valid():
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		panel.tooltip_text = "%s — click for the details." % name_text
		panel.gui_input.connect(func(event):
			if event is InputEventMouseButton \
					and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
					and (event as InputEventMouseButton).pressed:
				on_node.call(id, depth))
	else:
		panel.tooltip_text = name_text
	if ShopSystem.is_shop(id):
		panel.tooltip_text = "%s\n%s" % [panel.tooltip_text, ShopSystem.headline(id)]

	var art_rect := Rect2(Vector2.ZERO, Vector2(rect.size.x, maxf(8.0, rect.size.y - cap_h - 2.0)))
	if is_you:
		art_rect = you_cover(Rect2(Vector2.ZERO, rect.size), cap_h)
		_token_into(panel, art_rect, true, id)
	else:
		# The cover at its own shape, centred in the art area.
		art_rect = cover_rect(Rect2(Vector2.ZERO, rect.size), cap_h)
		var frame := Panel.new()
		frame.name = "Frame"
		frame.position = art_rect.position
		frame.size = art_rect.size
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_theme_stylebox_override("panel", UITheme.flat(INK, 5, 0, border_w, border))
		panel.add_child(frame)
		# THE COVER FILLS THE FRAME, cut to its shape (cover_crop).
		var game: GameData = GameLoop2.game_at(id)
		# On a crowded map (`ask_cover`, a Dash) one not decoded yet comes later.
		var ask: Callable = cfg.get("ask_cover", Callable())
		var tex: Texture2D = null
		if game != null:
			tex = game.cached_cover() if ask.is_valid() else game.cover_image
		var late: bool = tex == null and ask.is_valid() and LateCovers.has_art(game)
		if tex != null or late:
			var inset: float = float(border_w)
			var art := TextureRect.new()
			art.name = "Cover"
			var art_size: Vector2 = art_rect.size - Vector2(inset, inset) * 2.0
			if late:
				ask.call(art, game, func(t: Texture2D):
					art.texture = cover_crop(t, art_size) if t != null else null)
			else:
				art.texture = cover_crop(tex, art_size)
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_SCALE
			art.position = art_rect.position + Vector2(inset, inset)
			art.size = art_rect.size - Vector2(inset, inset) * 2.0
			art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			if is_visited or revisit:
				art.modulate = Color(1, 1, 1, 0.45)
			panel.add_child(art)

	# The top-LEFT corner of a WIDE box: what you
	# have DONE here, and how many ways there are on from here.
	#
	# The connection count is the one that changes the decision. A box is a place
	# the offering will be drawn from when you are standing on it, and the offering
	# is drawn from the neighbours — so a game with fourteen connections is a game
	# that will hand you a real choice, and a game with two is a corridor.
	var fought: int = GameStats.enemies_for(id).size()
	var links: int = RunGraph.open_degree(id)
	# The counts are in EVERY box's hover, badge or not: a narrow box has no room
	# for the badge, and the count is still the number the route is read for.
	if fought > 0 or links > 0:
		panel.tooltip_text = "%s\n%s" % [panel.tooltip_text, _badge_tip(fought, links)]
	if rect.size.x >= WIDE_W and (fought > 0 or links > 0):
		var marks: Array = []
		if fought > 0:
			marks.append("⚔%d" % fought)
		if links > 0:
			marks.append("⛓%d" % links)
		var badge: Label = _badge(" ".join(PackedStringArray(marks)), fought > 0, border_w)
		badge.position += art_rect.position
		size_mark(badge, art_rect.size.x, Vector2.ZERO)
		panel.add_child(badge)

	# The Amulet's 🏆, which its name chip used to carry, on the foot of its cover.
	if is_amulet:
		var cup := Label.new()
		cup.name = "AmuletMark"
		# The goal's mark: the Amulet's 🏆, or on the way home (Fracture 10's
		# Collapse) the start's 🏠, as the offered card's flag says.
		cup.text = "🏠" if GameState.carrying_amulet else "🏆"
		cup.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cup.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cup.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cup.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
		cup.add_theme_stylebox_override("normal", UITheme.flat(Color(UITheme.WELL, 0.92), 4, 0))
		cup.size = Vector2(26.0, 24.0)
		# CENTRED ON THE COVER'S TOP-RIGHT CORNER (the owner, 15 Dec 2026): half
		# off it, so the cover is not covered.
		cup.position = Vector2(art_rect.end.x, art_rect.position.y) - cup.size * 0.5
		size_mark(cup, art_rect.size.x, cup.size * 0.5)
		Cosmetics.apply_glyph(cup)
		panel.add_child(cup)
	return panel

# The ⚔ / ⛓ counts on a dark pill in a cover's top-left corner.
static func _badge(text: String, fought: bool, inset: int) -> Label:
	var badge := Label.new()
	badge.name = "Badge"
	badge.text = text
	badge.add_theme_font_size_override("font_size", UITheme.FONT_MICRO)
	badge.add_theme_color_override("font_color", UITheme.GOLD if fought else UITheme.TEXT)
	var backing := UITheme.flat(Color(UITheme.WELL, 0.85), 3, 0)
	backing.content_margin_left = 3
	backing.content_margin_right = 3
	badge.add_theme_stylebox_override("normal", backing)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.position = Vector2(inset + 2, inset + 1)
	return badge

# The cover's own rect inside a box: 3:4, as tall as the art area allows (or as
# wide, in a box too narrow for that), centred in it. Roads, frames and markers
# all meet the cover here, not the box around it.
static func cover_rect(rect: Rect2, cap_h: float) -> Rect2:
	var art_h: float = maxf(8.0, rect.size.y - cap_h - 2.0)
	var w: float = minf(rect.size.x, art_h * COVER_ASPECT) * COVER_SCALE
	var h: float = minf(art_h * COVER_SCALE, w / COVER_ASPECT)
	return Rect2(rect.position + Vector2((rect.size.x - w) * 0.5, (art_h - h) * 0.5), Vector2(w, h))

# Where a road meets a box: level with the middle of its cover, not of the cover
# and chip together.
static func cover_mid_y(rect: Rect2, cap_h: float) -> float:
	return rect.position.y + (rect.size.y - cap_h - 2.0) * 0.5

# The right-hand edge of your game in `rect` (_token_into): its cover's, like
# any game's.
static func token_right(rect: Rect2, cap_h: float) -> float:
	return you_cover(rect, cap_h).end.x

# YOUR GAME'S COVER: the same as any game's (COVER_SCALE).
static func you_cover(rect: Rect2, cap_h: float) -> Rect2:
	return cover_rect(rect, cap_h)

# YOUR TOKEN AHEAD OF A PREVIEW (`origin`): where you stand now, in a column of its
# own, with the road out of it into the game being considered.
static func origin_token(id: StringName, rect: Rect2, cfg: Dictionary) -> Control:
	var cap_h: float = float(cfg.get("caption_h", 0.0))
	var holder := Control.new()
	holder.name = "Origin"
	holder.position = rect.position
	holder.size = rect.size
	holder.mouse_filter = Control.MOUSE_FILTER_PASS
	holder.tooltip_text = "You are here: %s" % node_name(id)
	# With the Amulet in hand on the way home (Fracture 10's Collapse, §7.5):
	# the player icon "with the Amulet beside it while it is carried".
	_token_into(holder, you_cover(Rect2(Vector2.ZERO, rect.size), cap_h), true, id)
	return holder

# Where game `j` of `k` stands in a column of the stage's height: the same even
# share every column gives its games, so a stop behind you holds its games where
# the offering held them.
static func spot_y(j: int, k: int, stage_h: float, box_h: float) -> float:
	var n: int = maxi(1, k)
	var spacing: float = maxf(0.0, (stage_h - n * box_h) / float(n))
	return spacing * 0.5 + maxi(0, j) * (box_h + spacing)

# A STOP BEHIND YOU: the game you picked there, framed in the walked green, or one
# it was picked over, dimmed. Clicking either opens its card like any game.
static func past_box(id: StringName, rect: Rect2, chosen: bool, step: int,
		cfg: Dictionary) -> Control:
	var panel := Panel.new()
	panel.name = "Past%d_%s" % [step, id]
	panel.set_meta("past_step", step)
	panel.position = rect.position
	panel.size = rect.size
	panel.custom_minimum_size = rect.size
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.tooltip_text = ("Game %d: %s — you picked it" if chosen
		else "Game %d: %s was on offer") % [step, node_name(id)]
	var on_node: Callable = cfg.get("on_node", Callable())
	if on_node.is_valid():
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		panel.gui_input.connect(func(event):
			if event is InputEventMouseButton \
					and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
					and (event as InputEventMouseButton).pressed:
				on_node.call(id, -step))
	var area: Rect2 = cover_rect(Rect2(Vector2.ZERO, rect.size), float(cfg.get("caption_h", 0.0)))
	var frame := Panel.new()
	frame.name = "Frame"
	frame.position = area.position
	frame.size = area.size
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", UITheme.flat(INK, 5, 0, 3 if chosen else 2,
		WALKED_ON_PAPER if chosen else Color(INK, 0.4)))
	panel.add_child(frame)
	var game: GameData = GameLoop2.game_at(id)
	if game != null and game.cover_image != null:
		var art := TextureRect.new()
		art.name = "Cover"
		art.texture = game.cover_image
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_SCALE
		art.position = area.position + Vector2(3, 3)
		art.size = area.size - Vector2(6, 6)
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not chosen:
			art.modulate = Color(1, 1, 1, 0.3)
		panel.add_child(art)
	if not chosen:
		panel.modulate = Color(1, 1, 1, 0.85)
	return panel

# YOU, STANDING ON YOUR GAME (the owner, 15 Dec 2026: not a circle — "the thing
# the character is standing on" is the game they are on): that game's cover in
# `area`, framed in your green, with the CHARACTER (docs/fracture-design.md §7.5:
# the one going through the level, never the player) standing on its lower half,
# a shadow under their feet, and the Amulet beside them while it is being carried
# home. `PlayerMark` is the character and the 🏆 together — the part that hops.
static func _token_into(parent: Control, area: Rect2, with_amulet: bool,
		id: StringName = &"") -> void:
	var frame := Panel.new()
	frame.name = "Frame"
	frame.position = area.position
	frame.size = area.size
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", UITheme.flat(INK, 5, 0, 3, UITheme.SUCCESS))
	parent.add_child(frame)
	var game: GameData = GameLoop2.game_at(id) if id != &"" else null
	if game != null and game.cover_image != null:
		var art := TextureRect.new()
		art.name = "Cover"
		art.texture = game.cover_image
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_SCALE
		art.position = area.position + Vector2(3, 3)
		art.size = area.size - Vector2(6, 6)
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Dimmed a little, so the one standing on it is what the eye finds.
		art.modulate = Color(0.78, 0.78, 0.78)
		parent.add_child(art)
	var side: float = area.size.x * 0.62
	var mark := Control.new()
	mark.name = "PlayerMark"
	mark.size = Vector2(side, side)
	# AT THE COVER'S BOTTOM-LEFT (the owner, 15 Dec 2026), standing half off it,
	# so the cover is not covered: feet on its foot, out past its left edge.
	mark.position = Vector2(area.position.x - side * 0.42, area.end.y - side * 0.9)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(mark)
	var shadow := Panel.new()
	shadow.name = "Shadow"
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shadow.size = Vector2(side * 0.62, side * 0.12)
	shadow.position = Vector2((side - shadow.size.x) * 0.5, side - shadow.size.y * 0.7)
	shadow.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.BG_DEEP, 0.55),
		int(shadow.size.y * 0.5), 0))
	mark.add_child(shadow)
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	var tex: Texture2D = ch.shown_portrait() if ch != null else null
	if tex == null and ch != null:
		tex = ch.shown_icon()
	if tex != null:
		var token: TextureRect = UITheme.crisp_tex(tex, int(side))
		token.name = "Character"
		token.position = Vector2.ZERO
		token.size = Vector2(side, side)
		mark.add_child(token)
	if with_amulet and GameState.carrying_amulet:
		# The Amulet in hand, on the way home: the goal mark's own dark pill,
		# scaled with the cover like every other mark.
		# It was a gold FONT_SMALL glyph with no backing, lost on a busy cover.
		var amulet := Label.new()
		amulet.name = "CarriedAmulet"
		amulet.text = "🏆"
		amulet.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		amulet.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		amulet.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
		amulet.add_theme_stylebox_override("normal", UITheme.flat(Color(UITheme.WELL, 0.92), 4, 0))
		amulet.mouse_filter = Control.MOUSE_FILTER_IGNORE
		amulet.size = Vector2(26.0, 24.0)
		# ON THE COVER, NOT THE CHARACTER (the owner, 15 Dec 2026: at the
		# character's shoulder it sat on the picture). Centred on the cover's
		# top-right corner, where the goal's own mark sits. A child of the token
		# all the same, so it hops with the character and lands on the same
		# corner of the next cover; its place is given in the token's space.
		amulet.position = Vector2(area.end.x, area.position.y) - mark.position - amulet.size * 0.5
		size_mark(amulet, area.size.x, amulet.size * 0.5)
		Cosmetics.apply_glyph(amulet)
		mark.add_child(amulet)

# The part of a cover a box shows: as much as the box's shape allows, taken from
# a little below the TOP — where most covers put the title — rather than the
# middle, so a strip of a portrait cover still carries its logo.
static func cover_crop(tex: Texture2D, box: Vector2) -> Texture2D:
	var ts: Vector2 = tex.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0 or box.x <= 0.0 or box.y <= 0.0:
		return tex
	var want: float = box.x / box.y
	var region := Rect2(Vector2.ZERO, ts)
	if ts.x / ts.y < want:
		region.size.y = ts.x / want
		region.position.y = (ts.y - region.size.y) * 0.22
	else:
		region.size.x = ts.y * want
		region.position.x = (ts.x - region.size.x) * 0.5
	var at := AtlasTexture.new()
	at.atlas = tex
	at.region = region
	return at

# The corner badges in words. ⚔ is your record here; ⛓ is how many games this one
# connects to on the run's map — the pool the next offering is drawn from when
# you are standing on it, and the same count the offered card's own ⛓ line gives.
static func _badge_tip(fought: int, links: int) -> String:
	var lines: Array = []
	if fought > 0:
		lines.append("⚔ %d enem%s beaten here." % [fought, "y" if fought == 1 else "ies"])
	if links > 0:
		lines.append("⛓ %s — the pool the offering is drawn from here." % [
			Plural.count(links, "connection")])
	return "\n".join(PackedStringArray(lines))

# ---------------------------------------------------------------------------
# The box's CARD
#
# A box is a cover and a clipped name, which is all a map should be and
# nowhere near enough to decide anything on. Clicking one opens the game: its
# cover, where it sits on this route, what you have already done there, and
# whatever the caller can offer to do about it.
#
# It lives HERE, with the map, because every map wants it and they must not each
# write their own. The map window opens one beside its window; the popup a card
# opens draws one over its route column — same facts, same order, same wording,
# and only the ACTIONS differ (a preview has no sky to fly). The caller owns the
# frame and where it sits; this owns what is in it.
#
# `cfg`:
#   id       StringName  the game
#   name     String      what to call it — node_name()
#   role     String      the line under the title ("You are here.")
#   facts    Array       [[key, value], …] the caller's own route facts, first
#   actions  Array       [{"text": String, "tip": String, "action": Callable}]
#   on_close Callable    the Close button; omitted when unset
static func node_card_body(cfg: Dictionary) -> VBoxContainer:
	var id: StringName = cfg.get("id", &"")
	var game: GameData = Data.get_game(id)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var title := Label.new()
	title.text = String(cfg.get("name", "")) if String(cfg.get("name", "")) != "" \
		else (game.display_name if game != null else String(id))
	title.add_theme_font_size_override("font_size", UITheme.FONT_HEAD)
	title.add_theme_color_override("font_color", UITheme.GOLD)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)

	var role_text: String = String(cfg.get("role", ""))
	if role_text != "":
		var role := Label.new()
		role.text = role_text
		role.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
		role.add_theme_color_override("font_color", UITheme.ACCENT)
		role.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(role)

	# THE FACTS BESIDE THE PICTURE, not under it. The card was one tall column — a
	# 248px cover and then every fact stacked beneath it — and on a short window the
	# bottom of it was under a scrollbar. The cover is narrower now and the facts
	# stand to its left, and the two that were words about the picture's game (the
	# shop opened there, how often you have beaten it) are ON the picture: 🛒 in
	# its top-right corner, ⚔ and the count in its bottom-left.
	var row := HBoxContainer.new()
	row.name = "FactsAndCover"
	row.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	box.add_child(row)
	var facts := VBoxContainer.new()
	facts.name = "Facts"
	facts.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	facts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(facts)
	if game != null:
		var meta: Array = []
		if game.year > 0:
			meta.append(str(game.year))
		meta.append(RunGraph.type_label(game.type))
		var chip := Label.new()
		chip.text = "  •  ".join(PackedStringArray(meta)).to_upper()
		chip.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		chip.add_theme_color_override("font_color", RunGraph.type_color(game.type))
		facts.add_child(chip)
	for f in cfg.get("facts", []):
		if f is Array and (f as Array).size() >= 2:
			facts.add_child(card_fact(String(f[0]), String(f[1])))
	# The same number the box's ⛓ badge carries and the Atlas's card calls
	# "Connections", spelled out in the same words on all three.
	var links: int = RunGraph.open_degree(id)
	if links > 0:
		facts.add_child(card_fact("Connections", Plural.count(links, "game")))
	var amulet_runs: int = GameStats.amulet_wins(id)
	if amulet_runs > 0:
		facts.add_child(card_fact("👑 Amulet won", Plural.count(amulet_runs, "run")))
	if TierList.has_rating(id):
		var tier_i: int = TierList.tier_of(id)
		facts.add_child(card_fact("Your rating", "%d / 10%s" % [
			int(TierList.get_rating(id).get("score", 0)),
			("  (%s tier)" % TierList.tier_names[tier_i]) if tier_i >= 0
				and tier_i < TierList.tier_names.size() else ""]))
	row.add_child(card_cover(id, game))

	# EVERY GOAL DONE HERE, behind one button. The card used to list the enemies
	# beaten here, a row each, which on a game played often was most of the card;
	# the button opens them as the Collection's game page draws them — pictures,
	# grouped by kind, every kind of goal (GoalsBeatenView). Reached by path, so
	# the run's page does not compile it until it is pressed (test_page_load).
	var goals: int = GameStats.distinct_goals_count(id)
	if game != null and goals > 0:
		var btn := card_button("🏆  Goals Beaten (%d)" % goals, func():
			var host: Control = box
			while host.get_parent() is Control:
				host = host.get_parent()
			load(GOALS_VIEW_SCRIPT).open(host, game))
		btn.name = "GoalsBeaten"
		btn.tooltip_text = "Every goal you have completed at %s, by kind." % game.display_name
		box.add_child(btn)

	# Its tags, editable right after playing it — the same editor as the
	# Collection's game page, so an edit here is already true there.
	if game != null:
		box.add_child(card_heading("Tags"))
		box.add_child(TagEditor.make(game))

	box.add_child(HSeparator.new())
	for action in cfg.get("actions", []):
		if not (action is Dictionary):
			continue
		var cb = action.get("action")
		if not (cb is Callable) or not (cb as Callable).is_valid():
			continue
		var btn := card_button(String(action.get("text", "…")), cb)
		btn.tooltip_text = String(action.get("tip", ""))
		box.add_child(btn)
	# The real game, on every card that can reach it — the one action that is
	# never about the route, so no caller has to remember to ask for it.
	if game != null and game.has_launch_target():
		box.add_child(card_button("▶  Play the real game", func(): game.launch()))
	var on_close = cfg.get("on_close")
	if on_close is Callable and (on_close as Callable).is_valid():
		box.add_child(card_button(UITheme.CLOSE_TEXT, on_close))
	return box

const GOALS_VIEW_SCRIPT := "res://scripts/ui/GoalsBeatenView.gd"

# The cover's width inside a card, beside the facts column. 120 rather than 150:
# the card floats over the map it describes, and the owner asked for it to take
# less of it (Oct 2026). The cover is an identifier here, not the exhibit.
const CARD_ART_W := 120.0
const CARD_ART_MAX_H := 160.0
# The card's own width (RunMapModal's and GameChoiceModal's frame) — wide enough
# for the facts column beside the cover. Was 470; 400 with the narrower cover
# keeps the facts column the same ~200px it had.
const NODE_CARD_W := 400.0

# THE COVER, with what it can say for itself drawn on it: the node's KIND as its
# mark in the top-right corner (the same mark the route's box wears, bigger), and
# ⚔ and the times you have beaten the game in the bottom-right.
static func card_cover(id: StringName, game: GameData) -> Control:
	var tex: Texture2D = game.cover_image if game != null else null
	var size: Vector2 = UITheme.card_art_size(tex, CARD_ART_W, CARD_ART_MAX_H) \
		if tex != null else Vector2(CARD_ART_W, CARD_ART_W * 4.0 / 3.0)
	var stack := Control.new()
	stack.name = "Cover"
	stack.custom_minimum_size = size
	stack.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if tex != null:
		var art := UITheme.card_art(tex, CARD_ART_W, CARD_ART_MAX_H)
		art.set_anchors_preset(Control.PRESET_FULL_RECT)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.add_child(art)
	else:
		var blank := Panel.new()
		blank.add_theme_stylebox_override("panel", UITheme.flat(COL_PATH_BG, 6, 0, 1, UITheme.BORDER))
		blank.set_anchors_preset(Control.PRESET_FULL_RECT)
		blank.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.add_child(blank)

	if ShopSystem.is_shop(id):
		var shop_pill := _corner_pill(SHOP_MARK, UITheme.SHOP_GREEN, UITheme.FONT_LEAD)
		shop_pill.name = "ShopMarker"
		shop_pill.tooltip_text = ShopSystem.headline(id)
		shop_pill.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		shop_pill.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		shop_pill.offset_right = -CORNER_INSET
		shop_pill.offset_top = CORNER_INSET
		stack.add_child(shop_pill)

	var beaten: int = GameStats.beaten_count(id)
	var beaten_pill := _corner_pill("⚔ %d" % beaten,
		UITheme.GOLD if beaten > 0 else UITheme.TEXT_DIM, UITheme.FONT_LEAD)
	beaten_pill.name = "BeatenBadge"
	beaten_pill.tooltip_text = ("You have beaten %s %s." % [
		game.display_name if game != null else String(id), Plural.count(beaten, "time")]) \
		if beaten > 0 else "You have never beaten this game."
	# Bottom RIGHT: the rank has the left corner (§20.5).
	beaten_pill.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	beaten_pill.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	beaten_pill.grow_vertical = Control.GROW_DIRECTION_BEGIN
	beaten_pill.offset_right = -CORNER_INSET
	beaten_pill.offset_bottom = -CORNER_INSET
	stack.add_child(beaten_pill)
	# The game's rank, on the cover's bottom-left corner (§20.5).
	return RankBadge.wrap(stack, game.id if game != null else &"")

const CORNER_INSET := 4.0

# A dark pill with one short coloured line in it, for a corner of the cover.
static func _corner_pill(text: String, color: Color, font_size: int) -> PanelContainer:
	var pill := PanelContainer.new()
	var sb := UITheme.flat(Color(UITheme.WELL, 0.9), 6, 0, 1, color)
	sb.content_margin_left = UITheme.GAP_SNUG
	sb.content_margin_right = UITheme.GAP_SNUG
	sb.content_margin_top = UITheme.GAP_HAIR
	sb.content_margin_bottom = UITheme.GAP_HAIR
	pill.add_theme_stylebox_override("panel", sb)
	pill.mouse_filter = Control.MOUSE_FILTER_STOP
	var l := Label.new()
	l.name = "Text"
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(l)
	return pill

static func card_fact(key: String, value: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP)
	var k := Label.new()
	k.text = key
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	k.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	k.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	row.add_child(k)
	var v := Label.new()
	v.text = value
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	v.add_theme_color_override("font_color", UITheme.TEXT)
	row.add_child(v)
	return row

static func card_heading(text: String) -> Control:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	l.add_theme_color_override("font_color", UITheme.GOLD)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

static func card_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	b.pressed.connect(cb)
	return b

# The zoom at which a ladder of `ladder` px (measured at `zoom`) fits `room` px.
# Only ever shrinks — a short route is never blown up to fill the space — and
# never past `floor_zoom`, where the names stop being readable and scrolling a
# bigger ladder is the better deal.
#
# `slack` keeps a hair of room in hand: a route fitted to the last pixel raises a
# scrollbar for two pixels of overshoot, and the scrollbar then eats the room the
# fit was measured against.
static func fit_zoom(ladder: Vector2, room: Vector2, zoom: float,
		floor_zoom: float = 0.40, slack: float = 0.96) -> float:
	if room.x <= 0.0 or room.y <= 0.0 or ladder.x <= 0.0 or ladder.y <= 0.0:
		return 1.0
	return clampf(zoom * minf(room.x / ladder.x, room.y / ladder.y) * slack, floor_zoom, 1.0)

# Scroll `sc`, which holds the map `canvas`, to where you stand: your token ahead of
# the road, the cover you stand on, or on a preview with neither, the game the road
# starts from. Called once the map has been laid out.
static func scroll_to_you(sc: ScrollContainer, canvas: Control) -> void:
	if sc == null or canvas == null:
		return
	var you := canvas.find_child("Origin", true, false) as Control
	if you == null:
		var mark: Node = canvas.find_child("PlayerMark", true, false)
		you = mark.get_parent() as Control if mark != null else null
	if you == null:
		for c in canvas.get_children():
			if String(c.get_meta("route_key", "")).begins_with("0|"):
				you = c as Control
				break
	if you == null:
		return
	var at: Vector2 = you.global_position - (sc.get_child(0) as Control).global_position
	# Beside a LONG_COLUMN the road stands in the map's middle, all of it in view.
	var mid: float = canvas.custom_minimum_size.y * 0.5 \
		if canvas is GraphCanvas and (canvas as GraphCanvas).over_y > 0.0 else at.y + you.size.y * 0.5
	sc.scroll_vertical = int(maxf(0.0, mid - sc.size.y * 0.5))
	# …and across to it: the road behind you is to its LEFT, scrolled back to.
	sc.scroll_horizontal = int(maxf(0.0, at.x - PAD))

# ---------------------------------------------------------------------------
# GraphCanvas — the paper, and the arrow segments drawn on it behind the node
# boxes (which are added as its children).
#
# A ROUTE BIGGER THAN ITS WINDOW SCROLLS rather than shrinking past legible (the
# owner, 13 Dec 2026), so the paper can be dragged: press on the paper (not on a
# box, which opens its card) and pull, and whatever ScrollContainer holds the map
# scrolls with the pointer. The wheel still scrolls it too — the canvas passes
# every event it does not use on to its parents.
# ---------------------------------------------------------------------------
class GraphCanvas extends Control:
	var segments: Array = []          # [[Vector2 from, Vector2 to, bool rift, kind, bends], ...]
	# How wide the road BEHIND you is, at the map's left: scrolled back to, never
	# fitted to the window (ahead_size()).
	var back_x: float = 0.0
	# How much taller a LONG_COLUMN is than the road beside it: scrolled to as well.
	var over_y: float = 0.0
	var seg_colors: Array = []        # per segment: [] (the map's green) or [Color, …]
	var arrow_size: float = 9.0
	var _dragging: bool = false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_PASS

	# The map's size without the road behind you, or the rest of a list too long to
	# show: what a window is fitted to.
	func ahead_size() -> Vector2:
		return custom_minimum_size - Vector2(back_x, over_y)

	# The nearest ScrollContainer above the map, or null.
	func scroller() -> ScrollContainer:
		var n: Node = get_parent()
		while n != null:
			if n is ScrollContainer:
				return n
			n = n.get_parent()
		return null

	# Whether there is anything to drag: the map is bigger than what shows it.
	func can_pan() -> bool:
		var sc: ScrollContainer = scroller()
		return sc != null and (size.x > sc.size.x + 1.0 or size.y > sc.size.y + 1.0)

	# Move the view by `by` pixels of pointer travel. Public so a test can drag.
	func pan(by: Vector2) -> void:
		var sc: ScrollContainer = scroller()
		if sc == null:
			return
		sc.scroll_horizontal -= int(round(by.x))
		sc.scroll_vertical -= int(round(by.y))

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton \
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_dragging = (event as InputEventMouseButton).pressed and can_pan()
			mouse_default_cursor_shape = Control.CURSOR_DRAG if _dragging else Control.CURSOR_ARROW
			if _dragging:
				accept_event()
		elif event is InputEventMouseMotion and _dragging:
			pan((event as InputEventMouseMotion).relative)
			accept_event()

	func _draw() -> void:
		# The sheet, ruled like the drawn map's paper.
		draw_rect(Rect2(Vector2.ZERO, size), PAPER)
		var y: float = RULE_EVERY
		while y < size.y:
			draw_line(Vector2(0.0, y), Vector2(size.x, y), PAPER_RULE, 1.0)
			y += RULE_EVERY
		for k in range(segments.size()):
			var seg: Array = segments[k]
			var rift: bool = seg.size() > 2 and bool(seg[2])
			var kind: String = String(seg[3]) if seg.size() > 3 else ""
			var dashed: bool = rift or kind == "key" or kind == "stub"
			var own: Array = seg_colors[k] if k < seg_colors.size() else []
			var cols: Array = own if not own.is_empty() else [
				KEY_ON_PAPER if kind == "key" else (UITheme.RIFT.darkened(0.25) if rift else ARROW_ON_PAPER)]
			var w: float = 3.0 * (arrow_size / 9.0)
			# SEVERAL ROADS ALONG ONE EDGE (the ranked map) run side by side, each in
			# its own colour, rather than one painting over the others.
			for c in range(cols.size()):
				var shift: float = (c - (cols.size() - 1) * 0.5) * (w + 1.0)
				_draw_road(seg, cols[c], w, dashed, shift)

	# One road: its bends (route_around), then the last stretch and its head, all
	# moved `shift` pixels sideways off the line.
	func _draw_road(seg: Array, col: Color, w: float, dashed: bool, shift: float) -> void:
		var pts: PackedVector2Array = seg[4] if seg.size() > 4 \
			and seg[4] is PackedVector2Array else PackedVector2Array([seg[0], seg[1]])
		var dir0: Vector2 = (pts[pts.size() - 1] - pts[0])
		if dir0.length() < 0.001:
			return
		var off: Vector2 = Vector2(-dir0.y, dir0.x).normalized() * shift
		for i in range(pts.size() - 2):
			if dashed:
				draw_dashed_line(pts[i] + off, pts[i + 1] + off, col, w, arrow_size * 0.7, true)
			else:
				draw_line(pts[i] + off, pts[i + 1] + off, col, w, true)
		var a: Vector2 = pts[pts.size() - 2] + off
		var b: Vector2 = pts[pts.size() - 1] + off
		var dir: Vector2 = (b - a)
		if dir.length() < 0.001:
			return
		dir = dir.normalized()
		# Stop the line a touch short of the box so the arrowhead sits clear.
		var tip: Vector2 = b - dir * 2.0
		if dashed:
			# Dashed: a road, but not an influence.
			draw_dashed_line(a, tip - dir * arrow_size, col, w, arrow_size * 0.7, true)
		else:
			draw_line(a, tip - dir * arrow_size, col, w, true)
		# Arrowhead triangle at the child end.
		var perp: Vector2 = Vector2(-dir.y, dir.x) * (arrow_size * 0.5)
		var base: Vector2 = tip - dir * arrow_size
		draw_colored_polygon(PackedVector2Array([tip, base + perp, base - perp]), col)
