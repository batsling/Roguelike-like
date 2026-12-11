extends RefCounted

# WHAT A PLAYER WOULD SEE AS BROKEN on the screen as it stands, for the test bot
# (scripts/dev/PlayBot.gd), which reaches screens and states no hand-written test
# builds: a pack of forty pieces, a reward table at the end of a 30-game run, the
# longest game name on the map in the smallest card.
#
# `test_screens_fit.gd` asks one question of a few screens built by hand (does
# anything run off the canvas?). This asks seven, of whatever is up:
#
#   off the window   a visible Control that runs past the edge of the window
#   text over text   two pieces of text drawn on top of each other
#   squeezed text    wrapping text given a column too narrow to read
#   cut-off text     text clipped mid-letter, or stopped after its last line,
#                    with no "…" to say there was more
#   missing glyph    a character none of the label's fonts can draw (a box)
#   markup as text   a Label or Button showing BBCode ("[color=#4dc76b]+2[/color]")
#                    that only a RichTextLabel would draw as colour
#   stock look       Godot's own look rather than the game's: a button in the
#                    engine's grey, or text in its Open Sans (only by an explicit
#                    override now: UITheme.floor_engine_font made the game's font
#                    the one an undressed layer falls to). Either means a screen on
#                    a CanvasLayer nobody gave UITheme (UITheme.dress), since a
#                    theme does not travel down from the page to a layer. Every
#                    text in the game is VT323 or Px437 (the owner, 18 Nov 2026);
#                    reported once a screen
#
# Everything is measured as DRAWN, which is what makes it more than a tree walk:
#   * a parent that clips (a ScrollContainer, clip_contents) hides what runs past
#     it, so a long list in a scroll region is not "off the window", and a label
#     a clip cuts in half only counts for the half that shows;
#   * an opaque panel drawn later in the same layer hides what is under it, so a
#     popup over the page is not "text over text" with the page;
#   * text is measured where its alignment puts it inside its box, not as the
#     box, so two wide rows that each carry a short word don't "overlap".
#
# WHAT IT LEAVES ALONE, each because it is how the screen was designed:
#   * a name trimmed with "…" (a tile's one clipped line, LootGrid._fit_name_row);
#   * symbols stacked on symbols (the ★★★ over a chest's 🎁 badge);
#   * the toast stack (NotificationToasts), which floats over the page for a
#     couple of seconds by design and is checked for running off the window only;
#   * whatever the caller passes in `skip` (the bot's own status strip).
#
# Static and node-free apart from reading the tree, so a test can hand it a screen
# built by hand. `scan` returns one Dictionary a problem:
#   {"title", "where", "detail"}
# `where` is stable across runs and frames (the screen's script and the node's
# name with Godot's @-numbers taken out), so the report counts one problem seen
# a hundred times as one finding.

const EDGE_SLACK := 2.0          # px a Control may sit past the edge (rounding)
const OVERLAP_MIN := 0.25        # of the smaller text, before two texts "overlap"
const OVERLAP_PX := 4.0          # and at least this deep both ways
const SQUEEZE_CHARS := 4         # a wrapping column narrower than this many letters
const COVER_ALPHA := 0.9         # a panel at least this opaque hides what is under it
const FADED := 0.1               # text at or below this alpha is not being read

static var _glyph_cache: Dictionary = {}   # "font id|char" -> bool
static var _digits: RegEx = null
static var _bbcode: RegEx = null

static func scan(root: Node, box: Rect2, skip: Array = []) -> Array:
	var out: Array = []
	var texts: Array = []
	var covers: Array = []
	# Godot's own font as it was before Settings replaced it, and its own grey
	# button: what a screen nobody dressed shows.
	var engine: Theme = ThemeDB.get_default_theme()
	var engine_font: Font = UITheme.engine_font if UITheme.engine_font != null \
		else (engine.default_font if engine != null else null)
	var stock_button: StyleBox = engine.get_stylebox(&"normal", &"Button") \
		if engine != null else null
	var plain_screens: Dictionary = {}
	# Each step: the node, the clip its ancestors draw it in, its layer, the alpha
	# it is drawn at, the screen it belongs to, and whether an ancestor has already
	# been reported off the window (its children are, of course, off it too).
	var walk: Array = [[root, Rect2(Vector2(-1e7, -1e7), Vector2(2e7, 2e7)), 0, 1.0, "", false, false, 0]]
	# The highest layer a full-window opaque panel is drawn on (the haul screen's
	# scrim, a verdict): nothing on a layer under it can be seen, so nothing there
	# is a problem a player has.
	var hidden_below: int = -1000000000
	# …and on its OWN layer, everything drawn before it (the haul's summary page is
	# laid over the haul on the haul's layer: session VD filed the frame under it).
	var full_covers: Array = []   # [z, order, node]
	var order: int = 0
	while not walk.is_empty():
		var item: Array = walk.pop_back()
		var n: Node = item[0]
		var clip: Rect2 = item[1]
		var layer: int = item[2]
		var alpha: float = item[3]
		var screen: String = item[4]
		var off_done: bool = item[5]
		var passing: bool = item[6]
		var z: int = item[7]
		if skip.has(n):
			continue
		if n is CanvasLayer:
			if not (n as CanvasLayer).visible:
				continue
			layer = n.get_instance_id()
			z = (n as CanvasLayer).layer
			screen = _script_name(n, screen)
		elif n is CanvasItem:
			var ci: CanvasItem = n
			if _script_name(n, "") == "NotificationToasts":
				passing = true
			if not ci.visible:
				continue
			alpha *= ci.modulate.a
			if alpha <= FADED:
				continue
			if n is Control and n.get_script() != null and screen == "":
				screen = _script_name(n, screen)
		if n is Control:
			var c: Control = n
			order += 1
			var found: int = out.size()
			var r: Rect2 = c.get_global_rect()
			var shown: Rect2 = r.intersection(clip) if r.intersects(clip) else Rect2()
			if c.size.x > 0.0 and c.size.y > 0.0 and shown.has_area():
				if not off_done and not _inside(shown, box) and _carries_something(c):
					off_done = true
					out.append({"title": "runs off the window",
						"where": _where(c, screen),
						"detail": "%s size %s, window %s" % [_describe(c),
							r.size.round(), box.size]})
				var t: Dictionary = _text_of(c)
				if not t.is_empty():
					var tr: Rect2 = _text_rect(c, t)
					var seen: Rect2 = tr.intersection(clip) if tr.intersects(clip) else Rect2()
					if seen.has_area() and not passing:
						texts.append({"node": c, "rect": seen, "layer": layer, "z": z, "order": order,
							"text": String(t["text"]), "screen": screen})
					_check_text(c, t, tr, screen, out)
					if not plain_screens.has(layer) and _wordy(String(t["text"])):
						var why: String = ""
						if engine_font != null and t["font"] == engine_font:
							why = "in Godot's own font"
						elif c is Button and stock_button != null and not (c as Button).flat \
								and c.get_theme_stylebox(&"normal") == stock_button:
							why = "a button in Godot's stock grey"
						if why != "":
							plain_screens[layer] = true
							out.append({"title": "Godot's stock look, not the game's",
								"where": screen if screen != "" else _where(c, screen),
								"detail": "%s, %s: nothing above it carries UITheme (UITheme.dress)"
									% [_describe(c), why]})
				if alpha >= COVER_ALPHA and _is_cover(c):
					covers.append({"node": c, "rect": shown, "layer": layer, "order": order})
					if shown.grow(EDGE_SLACK).encloses(box):
						hidden_below = maxi(hidden_below, z)
						full_covers.append([z, order, c])
			for k in range(found, out.size()):
				out[k]["z"] = z
				out[k]["order"] = order
				out[k]["node"] = c
			if c.clip_contents or c is ScrollContainer:
				clip = shown
		var kids: Array = n.get_children()
		for i in range(kids.size() - 1, -1, -1):
			walk.append([kids[i], clip, layer, alpha, screen, off_done, passing, z])
	_overlaps(texts, covers, out)
	var seen_out: Array = []
	for p in out:
		var pz: int = int(p.get("z", 0))
		var hid: bool = pz < hidden_below
		if not hid and p.has("order"):
			for cov in full_covers:
				# Drawn later on the same layer, and not inside what was found (a
				# panel's own child is not what hides it).
				if int(cov[0]) == pz and int(cov[1]) > int(p["order"]) \
						and not (is_instance_valid(p["node"]) and (p["node"] as Node).is_ancestor_of(cov[2])):
					hid = true
					break
		p.erase("z")
		p.erase("order")
		p.erase("node")
		if not hid:
			seen_out.append(p)
	return seen_out

# --- one text at a time --------------------------------------------------------

# The text a Control draws, with what it is drawn in: {} for one that draws none.
static func _text_of(c: Control) -> Dictionary:
	var text: String = ""
	if c is Label:
		text = (c as Label).text
	elif c is Button:
		text = (c as Button).text
	elif c is RichTextLabel:
		text = (c as RichTextLabel).get_parsed_text()
	elif c is LineEdit:
		text = (c as LineEdit).text
	else:
		return {}
	if text.strip_edges() == "":
		return {}
	if c is Label and (c as Label).uppercase:
		text = text.to_upper()
	return {"text": text, "font": c.get_theme_font(&"normal_font" if c is RichTextLabel else &"font"),
		"size": c.get_theme_font_size(&"normal_font_size" if c is RichTextLabel else &"font_size")}

# Where the words sit inside a Control's box, in the canvas's coordinates.
static func _text_rect(c: Control, t: Dictionary) -> Rect2:
	var font: Font = t["font"]
	var fs: int = int(t["size"])
	var inner := Rect2(Vector2.ZERO, c.size)
	var style: StyleBox = null
	if c is Label:
		style = c.get_theme_stylebox(&"normal")
	elif c is Button:
		style = c.get_theme_stylebox(&"normal")
	if style != null:
		inner = inner.grow_individual(-style.get_margin(SIDE_LEFT), -style.get_margin(SIDE_TOP),
			-style.get_margin(SIDE_RIGHT), -style.get_margin(SIDE_BOTTOM))
	var want := Vector2.ZERO
	var halign: int = HORIZONTAL_ALIGNMENT_LEFT
	var valign: int = VERTICAL_ALIGNMENT_TOP
	if c is Label:
		var l: Label = c
		halign = l.horizontal_alignment
		valign = l.vertical_alignment
		if l.autowrap_mode != TextServer.AUTOWRAP_OFF:
			want = font.get_multiline_string_size(String(t["text"]), HORIZONTAL_ALIGNMENT_LEFT,
				maxf(inner.size.x, 1.0), fs, l.max_lines_visible if l.max_lines_visible > 0 else -1)
		else:
			want = font.get_multiline_string_size(String(t["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	elif c is Button:
		halign = (c as Button).alignment
		valign = VERTICAL_ALIGNMENT_CENTER
		want = font.get_string_size(String(t["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var icon: Texture2D = (c as Button).icon
		if icon != null:
			want.x += minf(icon.get_width(), inner.size.x) + 4.0
	else:
		want = inner.size
	want = Vector2(minf(want.x, inner.size.x), minf(want.y, inner.size.y))
	var pos: Vector2 = inner.position
	match halign:
		HORIZONTAL_ALIGNMENT_CENTER:
			pos.x += (inner.size.x - want.x) * 0.5
		HORIZONTAL_ALIGNMENT_RIGHT:
			pos.x += inner.size.x - want.x
		HORIZONTAL_ALIGNMENT_FILL:
			want.x = inner.size.x
	match valign:
		VERTICAL_ALIGNMENT_CENTER:
			pos.y += (inner.size.y - want.y) * 0.5
		VERTICAL_ALIGNMENT_BOTTOM:
			pos.y += inner.size.y - want.y
		VERTICAL_ALIGNMENT_FILL:
			want.y = inner.size.y
	return c.get_global_transform() * Rect2(pos, want)

static func _check_text(c: Control, t: Dictionary, _tr: Rect2, screen: String, out: Array) -> void:
	var text: String = String(t["text"])
	var font: Font = t["font"]
	var fs: int = int(t["size"])
	# Markup only a RichTextLabel reads, printed by a control that does not.
	if not c is RichTextLabel:
		if _bbcode == null:
			_bbcode = RegEx.create_from_string(
				"\\[/?(color|b|i|u|s|url|font_size|font|center|right|lb|rb)(=[^\\]]*)?\\]")
		var m: RegExMatch = _bbcode.search(text)
		if m != null:
			out.append({"title": "formatting code shown as text",
				"where": _where(c, screen),
				"detail": "%s in %s" % [m.get_string(), _describe(c)]})
	# A character no font in the chain has is drawn as a box with its code in it.
	if font != null:
		for ch in _missing_chars(font, text):
			out.append({"title": "a character the font cannot draw",
				"where": _where(c, screen),
				"detail": "U+%04X in %s" % [ch, _describe(c)]})
			break
	if c is Label:
		var l: Label = c
		var full: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		# Wrapping into a column a few letters wide: one word, or one letter, a line.
		if l.autowrap_mode != TextServer.AUTOWRAP_OFF and l.size.x < fs * SQUEEZE_CHARS * 0.5 \
				and text.length() > SQUEEZE_CHARS * 2 and l.get_line_count() > 3:
			out.append({"title": "text squeezed into a narrow column",
				"where": _where(c, screen),
				"detail": "%d px wide, %d lines: %s" % [int(l.size.x), l.get_line_count(),
					_describe(c)]})
		# Cut short with nothing to say so: a hard clip through the letters. A "…" is
		# a trim the screen was designed to make, and is left alone.
		elif l.autowrap_mode == TextServer.AUTOWRAP_OFF and not text.contains("\n") \
				and l.clip_text and l.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING \
				and full > l.size.x + 1.0:
			out.append({"title": "text cut off",
				"where": _where(c, screen),
				"detail": "%d of %d px shown: %s" % [int(l.size.x), int(full), _describe(c)]})
		elif l.autowrap_mode != TextServer.AUTOWRAP_OFF and l.max_lines_visible > 0 \
				and l.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING \
				and l.get_line_count() > l.max_lines_visible:
			out.append({"title": "text cut off",
				"where": _where(c, screen),
				"detail": "%d of %d lines shown: %s" % [l.max_lines_visible, l.get_line_count(),
					_describe(c)]})
	elif c is Button and (c as Button).clip_text \
			and (c as Button).text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING:
		var b: Button = c
		var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if w > b.size.x + 1.0:
			out.append({"title": "text cut off",
				"where": _where(c, screen),
				"detail": "%d of %d px shown: %s" % [int(b.size.x), int(w), _describe(c)]})

static func _missing_chars(font: Font, text: String) -> Array:
	var out: Array = []
	# By the font OBJECT: two FontFiles can answer get_rid() alike, which once
	# lent the engine's default font's "no 🛞" to a Px437 button.
	var rid: String = str(font.get_instance_id())
	for i in text.length():
		var ch: int = text.unicode_at(i)
		if ch < 0x20 or ch == 0x20 or ch == 0xA0 or (ch >= 0xFE00 and ch <= 0xFE0F) \
				or ch == 0x200D or (ch >= 0x200B and ch <= 0x200F):
			continue
		var key: String = "%s|%d" % [rid, ch]
		if not _glyph_cache.has(key):
			_glyph_cache[key] = font.has_char(ch)
		if not bool(_glyph_cache[key]):
			out.append(ch)
	return out

# --- text against text -----------------------------------------------------------

# Two texts in the same layer whose words cross, where nothing opaque drawn after
# the lower one covers it. Swept along x so a page of 500 labels is not 125,000
# comparisons.
static func _overlaps(texts: Array, covers: Array, out: Array) -> void:
	texts.sort_custom(func(a, b): return (a["rect"] as Rect2).position.x < (b["rect"] as Rect2).position.x)
	var reported: Dictionary = {}
	for i in texts.size():
		var a: Dictionary = texts[i]
		var ra: Rect2 = a["rect"]
		for j in range(i + 1, texts.size()):
			var b: Dictionary = texts[j]
			var rb: Rect2 = b["rect"]
			if rb.position.x >= ra.end.x:
				break
			if a["layer"] != b["layer"] or not ra.intersects(rb):
				continue
			var na: Control = a["node"]
			var nb: Control = b["node"]
			if na.is_ancestor_of(nb) or nb.is_ancestor_of(na):
				continue
			var cross: Rect2 = ra.intersection(rb)
			if cross.size.x < OVERLAP_PX or cross.size.y < OVERLAP_PX:
				continue
			var smaller: float = minf(ra.get_area(), rb.get_area())
			if smaller <= 0.0 or cross.get_area() < smaller * OVERLAP_MIN:
				continue
			# The same words stacked on themselves are a drop shadow or a glow.
			if a["text"] == b["text"] and absf(ra.position.y - rb.position.y) < 4.0:
				continue
			# Symbols on symbols are a picture drawn in glyphs (★★★ over a 🎁).
			if not _wordy(String(a["text"])) and not _wordy(String(b["text"])):
				continue
			var lower: Dictionary = a if int(a["order"]) < int(b["order"]) else b
			if _covered(lower, cross, covers):
				continue
			var key: String = "%d|%d" % [na.get_instance_id(), nb.get_instance_id()]
			if reported.has(key):
				continue
			reported[key] = true
			var upper: Dictionary = b if lower == a else a
			out.append({"title": "text drawn over other text", "z": int(lower["z"]),
				"where": "%s  x  %s" % [_where(lower["node"], lower["screen"]),
					_node_name(upper["node"])],
				"detail": "%s over %s, crossing %s" % [_describe(upper["node"]),
					_describe(lower["node"]), cross.size.round()]})

# Whether a text has a letter or a digit in it, rather than only symbols.
static func _wordy(text: String) -> bool:
	for i in text.length():
		var ch: String = text[i]
		if ch.to_upper() != ch.to_lower() or (ch >= "0" and ch <= "9"):
			return true
	return false

# Whether an opaque panel drawn after `lower` (and not one of its own ancestors)
# hides most of where the two texts cross.
static func _covered(lower: Dictionary, cross: Rect2, covers: Array) -> bool:
	var ln: Control = lower["node"]
	for c in covers:
		if c["layer"] != lower["layer"] or int(c["order"]) <= int(lower["order"]):
			continue
		var cn: Control = c["node"]
		if cn.is_ancestor_of(ln):
			continue
		var cr: Rect2 = c["rect"]
		if cr.intersects(cross) and cr.intersection(cross).get_area() >= cross.get_area() * 0.8:
			return true
	return false

static func _is_cover(c: Control) -> bool:
	if c is ColorRect:
		return (c as ColorRect).color.a >= COVER_ALPHA
	if c is Panel or c is PanelContainer:
		var sb: StyleBox = c.get_theme_stylebox(&"panel")
		return sb is StyleBoxFlat and (sb as StyleBoxFlat).draw_center \
			and (sb as StyleBoxFlat).bg_color.a >= COVER_ALPHA
	if c is TextureRect:
		return (c as TextureRect).texture != null
	return false

# --- naming what was found -------------------------------------------------------

static func _inside(r: Rect2, box: Rect2) -> bool:
	return r.position.x >= box.position.x - EDGE_SLACK and r.position.y >= box.position.y - EDGE_SLACK \
		and r.end.x <= box.end.x + EDGE_SLACK and r.end.y <= box.end.y + EDGE_SLACK

# A Control a player would miss if it were off the window: one that draws
# something, not a bare container that only holds things.
static func _carries_something(c: Control) -> bool:
	if not _text_of(c).is_empty():
		return true
	if c is TextureRect:
		return (c as TextureRect).texture != null
	if c is BaseButton or c is Panel or c is PanelContainer or c is ColorRect:
		return not (c is ColorRect and c.mouse_filter == Control.MOUSE_FILTER_IGNORE
			and (c as ColorRect).color.a < COVER_ALPHA)
	return false

static func _script_name(n: Node, fallback: String) -> String:
	var s: Script = n.get_script()
	if s != null and s.resource_path != "":
		return s.resource_path.get_file().get_basename()
	return fallback

static func _node_name(n: Node) -> String:
	var name: String = String(n.name)
	if name.begins_with("@"):
		name = n.get_class()
	return name

# Stable across frames and runs: the screen's script, then up to two ancestors
# that carry a real name, then the node.
static func _where(c: Control, screen: String) -> String:
	var parts: Array = [_node_name(c)]
	var p: Node = c.get_parent()
	while p != null and parts.size() < 3:
		if not String(p.name).begins_with("@"):
			parts.push_front(String(p.name))
		if p.get_script() != null and _script_name(p, "") == screen:
			break
		p = p.get_parent()
	# Numbers out ("Slot12" and "Slot31" are one place), as the report does to titles.
	if _digits == null:
		_digits = RegEx.create_from_string("\\d+")
	return "%s: %s" % [screen if screen != "" else "page", _digits.sub("/".join(parts), "#", true)]

static func _describe(c: Control) -> String:
	var t: Dictionary = _text_of(c)
	var words: String = String(t.get("text", "")).replace("\n", " / ").left(60)
	var at: Vector2 = c.get_global_rect().position.round()
	return ("%s \"%s\" at %s" % [c.get_class(), words, at]) if words != "" \
		else "%s at %s" % [c.get_class(), at]
