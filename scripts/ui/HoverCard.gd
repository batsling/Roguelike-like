class_name HoverCard
extends RefCounted

# HoverCard — the small themed card that appears when the mouse rests on
# something you could click to read in full.
#
# The run draws four kinds of thing you can click for a card: an ENEMY on the
# board (EnemyInfoCard), an ITEM in the pack (ItemInfoCard), a STATUS on a body,
# and the ENEMY TURNS readout on the pressure bar. All four had a hover already
# and all four spent it on `tooltip_text` — Godot's stock tooltip, which is grey
# system chrome with a wall of plain text in it, on a page that is otherwise
# entirely hand-drawn. The information was there and nobody read it.
#
# This is the same information as a CARD: the art, the name in the thing's own
# colour, its statuses as pips, and the one or two lines that actually decide
# something. A condensed version of what clicking opens, which is what a hover is
# for — the fast read on the way past, with the full card one click away.
#
# ---------------------------------------------------------------------------
# How to use it
#
# Godot only calls `_make_custom_tooltip` on a Control whose OWN script defines
# it, and only when `tooltip_text` is non-empty. So a hoverable node is either a
# `HoverPanel` / `HoverBox` (the two wrappers below, which is what code-built
# panels and containers use) or a class that adds the two-line override itself:
#
#     func _make_custom_tooltip(_for_text: String) -> Object:
#         return HoverCard.of(self)
#
# and every one of them is filled in the same way:
#
#     HoverCard.attach(node, {"title": e.display_name, "accent": threat, ...})
#
# `attach` stores the model and seeds `tooltip_text`, so a build that somehow
# misses the override still shows the plain text rather than nothing.
#
# ---------------------------------------------------------------------------
# The model
#
#   title     String        the name, drawn in `accent`
#   accent    Color         the thing's own colour (threat tier, item class, …)
#   art       Texture2D     optional thumbnail, left of the title
#   art_size  int           optional side of the thumbnail when ART is too small
#                           (an enemy on the board, whose hover is its close-up)
#   art_path  String        the same, loaded only when the card is shown — for a
#                           grid of game covers, which load lazily (GameData)
#   subtitle  String        optional small dim line under the title (its class,
#                           its type — what it IS, as against what it does)
#   pips      Array         optional [{art: Texture2D, text: String, good: bool}]
#                           drawn as a compact row under the heading
#   gallery   Array         optional [{art: Texture2D, text: String, dark: bool}]
#                           drawn as a row of PICTURES with a caption under each,
#                           for a thing that is several pictures at once (an icon
#                           set: Risk of Rain 2's three difficulties, Enter the
#                           Gungeon's four chests). `dark` draws the picture as a
#                           black silhouette, the way a locked look is drawn.
#   lines     Array         the facts. KEEP IT TO TWO — this is the condensed
#                           read, and a card that needs four lines is a card the
#                           player should be clicking. Usually plain Strings; an
#                           entry of {"header": "Goals"} instead draws a SECTION
#                           HEADER, for the one card that genuinely carries two
#                           kinds of fact at once (an enemy's goal and its
#                           abilities, §7.6). A header is not a fact and does not
#                           count toward the two.
#   note      String        optional faint last line (a hint, a caveat)
#   keywords  bool          optional: true to explain the keywords the subtitle
#                           and lines name in small cards below, after the player has rested on
#                           the card for Keywords.REVEAL_DELAY seconds

const ART := 44.0
const WRAP := 250.0
const META := "hover_card"
# Set on a node to give it a game's profile as its hover (`profile`).
const PROFILE_META := "hover_profile"
const PROFILE_NOTE := "hover_profile_note"
const PROFILE_NOTE_COLOR := "hover_profile_note_color"
const PROFILE_SCRIPT := "res://scripts/ui/GameProfile.gd"

# Make `node`'s hover the profile of the game `game_id`, with `note` as its first
# line. The node must be one of the hover wrappers (HoverPanel, HoverButton…).
static func profile(node: Control, game_id: StringName, note: String = "",
		note_color: Color = UITheme.ACCENT) -> void:
	if node == null:
		return
	node.set_meta(PROFILE_META, String(game_id))
	node.set_meta(PROFILE_NOTE, note)
	node.set_meta(PROFILE_NOTE_COLOR, note_color)
	if node.tooltip_text == "":
		node.tooltip_text = " "

# Store `cfg` on `node` and seed the plain tooltip Godot needs before it will ask
# for a custom one. Safe to call on any Control; the card only appears on the
# ones whose script defines `_make_custom_tooltip` (see the header).
static func attach(node: Control, cfg: Dictionary) -> void:
	if node == null or not is_instance_valid(node):
		return
	node.set_meta(META, cfg)
	# The fallback text, and the switch that makes Godot ask at all. Title plus
	# the first fact is the most useful thing a plain string can be.
	var lines: Array = cfg.get("lines", [])
	var fallback: String = String(cfg.get("title", ""))
	# The first FACT, not the first entry: a section header is a label for what
	# follows, and "Goals" alone is a worse plain tooltip than no line at all.
	for line in lines:
		if line is Dictionary:
			continue
		var first: String = String(line).strip_edges()
		if first != "":
			fallback += "\n%s" % first
			break
	node.tooltip_text = fallback if fallback.strip_edges() != "" else " "

# A ONE-LINE READOUT THAT HOVERS AS A CARD: `text` in `color`, inside a bare
# HoverPanel whose card is titled `title` and carries `text` and then `tip`'s
# lines, keywords on. For a line that names a keyword (Pressure, Enemy Turn) in a
# column where a Label alone would only take a plain tooltip.
static func line(text: String, color: Color, title: String, tip: String,
		font_size: int = UITheme.FONT_SMALL) -> Control:
	var panel := HoverPanel.new()
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(l)
	var lines: Array = [text.trim_prefix("☠").strip_edges()]
	for t in tip.split("\n"):
		if t.strip_edges() != "":
			lines.append(t.strip_edges())
	attach(panel, {"title": title, "accent": color, "lines": lines, "keywords": true})
	return panel

# The card for whatever was attached to `node`, or null when nothing was — which
# is what `_make_custom_tooltip` must return to fall back to the plain tooltip.
static func of(node: Control) -> Control:
	if node == null:
		return null
	# A GAME'S PROFILE (GameProfile.gd), for a node that names a game rather than
	# carrying a card: the header strip's covers. Built only when hovered.
	if node.has_meta(PROFILE_META):
		var game: GameData = Data.get_game(StringName(node.get_meta(PROFILE_META)))
		return load(PROFILE_SCRIPT).build(game, String(node.get_meta(PROFILE_NOTE, "")),
			node.get_meta(PROFILE_NOTE_COLOR, UITheme.ACCENT))
	if not node.has_meta(META):
		return null
	var cfg = node.get_meta(META)
	return build(cfg) if cfg is Dictionary else null

# The hover for `node`: its card when one is attached, else its plain text in a
# compact wrapped box. What HoverButton (and the other hover wrappers) return
# from `_make_custom_tooltip`.
static func tip(node: Control, for_text: String) -> Control:
	var card: Control = of(node)
	if card != null:
		return card
	return text_card(for_text)

# The widest a plain-text hover gets before it wraps. A little wider than a card's
# lines (WRAP) because it has no art or title beside it to line up with.
const TEXT_WRAP := 280.0

# A plain tooltip, as a small box that WRAPS: as narrow as its longest line when
# that fits, TEXT_WRAP wide when it doesn't. Null for blank text, which is what
# `_make_custom_tooltip` returns to show nothing.
static func text_card(text: String) -> Control:
	text = text.strip_edges()
	if text == "":
		return null
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.BG_DEEP, 0.985), 6, 8, 1, UITheme.BORDER))
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	l.add_theme_color_override("font_color", UITheme.TEXT)
	var font: Font = UITheme.shared().default_font
	if font == null:
		font = ThemeDB.fallback_font
	var widest: float = 0.0
	for line in text.split("\n"):
		widest = maxf(widest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT,
			-1, UITheme.FONT_BODY).x)
	if widest > TEXT_WRAP:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(TEXT_WRAP, 0)
	panel.add_child(l)
	return panel

# Build the card itself. Public so a test can assert what a hover would say
# without going near the mouse.
static func build(cfg: Dictionary) -> Control:
	var accent: Color = cfg.get("accent", UITheme.GOLD)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",
		UITheme.flat(Color(UITheme.BG_DEEP, 0.985), 8, 10, 1,
			accent.lerp(UITheme.BORDER, 0.35)))

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	panel.add_child(col)

	# The heading: art on the left, name and what-it-is stacked beside it. The
	# art is what identifies the thing — it is the same picture the full card
	# opens with, and the reason this is a card rather than a sentence.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UITheme.GAP)
	col.add_child(head)
	# THROUGH `crisp_tex`, like every other surface that draws content art. This
	# used to build the TextureRect by hand with the same three properties and one
	# missing: `UITheme.apply_crisp`, which switches a texture being drawn LARGER
	# than its own pixels to NEAREST filtering. Without it the hover was the one
	# place in the game where small art was smeared — a 14x18 card face at 44px is
	# a 2.9x upscale, and linear filtering turns it to mush. Pills and potions were
	# quietly suffering the same thing; cards are just where it became obvious.
	var art: Texture2D = cfg.get("art")
	if art == null and String(cfg.get("art_path", "")) != "" \
			and ResourceLoader.exists(String(cfg["art_path"])):
		art = load(String(cfg["art_path"])) as Texture2D
	if art != null:
		var tex: TextureRect = UITheme.crisp_tex(art, int(cfg.get("art_size", ART)))
		tex.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(tex)

	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", UITheme.GAP_NONE)
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(names)
	var title := Label.new()
	title.text = String(cfg.get("title", ""))
	title.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	title.add_theme_color_override("font_color", accent)
	names.add_child(title)
	var subtitle: String = String(cfg.get("subtitle", ""))
	if subtitle != "":
		var sub := Label.new()
		sub.text = subtitle
		sub.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		sub.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
		names.add_child(sub)

	# What is riding on it, as icons rather than as a sentence. This is the half
	# of an enemy's state that a plain tooltip could only spell out, and spelling
	# out three statuses is three lines nobody reads on the way past.
	var pips: Array = cfg.get("pips", [])
	if not pips.is_empty():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
		col.add_child(row)
		for pip in pips:
			row.add_child(_pip(pip))

	var gallery: Array = cfg.get("gallery", [])
	if not gallery.is_empty():
		var shelf := HBoxContainer.new()
		shelf.name = "Gallery"
		shelf.add_theme_constant_override("separation", UITheme.GAP)
		col.add_child(shelf)
		for shot in gallery:
			shelf.add_child(_shot(shot))

	for line in cfg.get("lines", []):
		# A SECTION HEADER, for a card carrying two kinds of fact. Drawn small,
		# uppercase and faint so it reads as a label over the lines beneath rather
		# than as another fact competing with them.
		if line is Dictionary:
			var section: String = String(line.get("header", "")).strip_edges()
			if section == "":
				continue
			var h := Label.new()
			h.text = section.to_upper()
			h.add_theme_font_size_override("font_size", UITheme.FONT_TINY)
			h.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
			col.add_child(h)
			continue
		var text: String = String(line).strip_edges()
		if text == "":
			continue
		# A line whose Stun or Shield number moved (LiveNumbers) carries colour,
		# and draws as rich text; every other line is the Label it always was.
		var l: Control = LiveNumbers.body(text, UITheme.TEXT, UITheme.FONT_BODY)
		l.custom_minimum_size = Vector2(WRAP, 0)
		col.add_child(l)

	var note: String = String(cfg.get("note", "")).strip_edges()
	if note != "":
		var n := Label.new()
		n.text = note
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		n.custom_minimum_size = Vector2(WRAP, 0)
		n.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		n.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
		col.add_child(n)
	# KEYWORDS: a card that opts in grows small cards explaining the keywords its
	# lines name, after the player has rested on it a while (Keywords.REVEAL_DELAY).
	if cfg.get("keywords", false):
		# The subtitle too: a curse card names its keywords there ("Eternal").
		var said: PackedStringArray = PackedStringArray([String(cfg.get("subtitle", ""))])
		for line in cfg.get("lines", []):
			if not line is Dictionary:
				said.append(String(line))
		return Keywords.with_delayed_cards(panel, "\n".join(said))
	return panel

# One picture of a gallery, with its caption under it.
const GALLERY_ART := 56

static func _shot(shot: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	var art: Texture2D = shot.get("art")
	if art != null:
		var tex: TextureRect = UITheme.crisp_tex(art, GALLERY_ART)
		# A picture much bigger than its box goes through its mipmaps rather than
		# being point-shrunk, as on the Customization screen's tiles.
		if maxi(art.get_width(), art.get_height()) > GALLERY_ART * 2:
			tex.texture = UITheme.smooth_copy(art)
			tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		tex.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		if bool(shot.get("dark", false)):
			tex.modulate = Color(0, 0, 0, 1)
		box.add_child(tex)
	var caption := Label.new()
	caption.text = String(shot.get("text", ""))
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", UITheme.FONT_TINY)
	caption.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	box.add_child(caption)
	return box

# One status pip: its art (or its initial when it has none) with the stack count
# beside it, gold for something working FOR the thing and red for a tax — the
# same reading the board's own chips use.
static func _pip(pip: Dictionary) -> Control:
	var good: bool = bool(pip.get("good", false))
	var tint: Color = UITheme.GOLD if good else UITheme.DANGER
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel",
		UITheme.flat(tint.lerp(UITheme.BG, 0.75), 3, 2, 1, tint.lerp(UITheme.BORDER, 0.35)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	chip.add_child(row)
	var art: Texture2D = pip.get("art")
	if art != null:
		row.add_child(UITheme.crisp_tex(art, 14))
	var label := Label.new()
	label.text = String(pip.get("text", ""))
	label.add_theme_font_size_override("font_size", UITheme.FONT_TINY)
	label.add_theme_color_override("font_color", tint)
	row.add_child(label)
	return chip
