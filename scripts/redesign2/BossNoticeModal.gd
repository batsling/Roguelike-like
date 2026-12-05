class_name BossNoticeModal
extends Control

# BossNoticeModal — "the next game is a boss round" (docs/games-first-redesign.md
# §7.1), as a popup rather than a banner.
#
# It used to be a strip that appeared above the offering, which is exactly the
# wrong shape for it: the warning arrives between two games, so the strip shoved
# the offering, the checklist and the board down the page at the moment the
# player was reading them, and then sat there for the whole round taking a row of
# a page built to fit one screen. A thing that happens ONCE and has to be
# acknowledged is a popup; a thing that is true for a while is a banner. This is
# the first kind.
#
# What it says is the part a banner never had room for: the NEXT spawn event is
# the capstone (§19.6) — the tier steps, the board grows, and a boss walks on with
# whatever else arrives. Bombs do nothing to one, and since the capstone is not
# any card's enemy (nor one of `arrivals`), no Scramble, Bash or Transmute can
# send it back. It used to say every card on the table was a boss, which was the
# every-third-GAME rule that §19.6 retired.
#
# Built in code on its own CanvasLayer, like every other 2.0 modal.
#
# IT ALSO EMBEDS (`embed`), as a banner on the post-combat screen. A boss round is
# announced BETWEEN two games, which is exactly when that screen is up — so the
# warning is a section of it rather than a popup that lands after the player has
# already dismissed one. Embedded it loses its own panel and its "Face it" button
# (the screen's own way out is the acknowledgement) and keeps everything that
# matters: the two rules, the tier, and the portraits that still open a card.

signal finished

const PANEL_SIZE := Vector2(560, 0)
const ACCENT := Color(1.0, 0.62, 0.24)
const ART_PX := 96
# The portraits are drawn smaller in a banner than in a popup: the banner shares a
# column with the fight's numbers and a chest, where the popup had the screen.
const EMBED_ART_PX := 64

var _tier_name: String = ""
var _bosses: Array = []              # GoalEnemyData standing on the offered cards
var _layer: CanvasLayer = null
var _panel: PanelContainer = null
var _done: bool = false
# EMBEDDED MODE. `_slot` is the container this banner is a section of, and
# `_card_host` is what an opened boss card mounts on — as a modal that is `self`,
# a full-rect Control on a layer of its own; embedded, `self` is a parked
# controller with no size and a card added to it would never be seen.
var _slot: Container = null
var _card_host: Node = null


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


# `bosses` are the bosses the offering is about to put on the table — the cards
# already name them one popup down (GameChoiceModal), so showing their portraits
# here gives away nothing and makes the warning about something rather than about
# the word "boss".
static func open(host: Node, tier_name: String, bosses: Array = []) -> BossNoticeModal:
	var modal := BossNoticeModal.new()
	modal._tier_name = tier_name
	modal._bosses = bosses
	modal._layer = CanvasLayer.new()
	modal._layer.layer = UITheme.Layer.EVENT
	modal._layer.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(modal._layer)
	modal._layer.add_child(modal)
	modal._build()
	return modal


# The same warning as a banner inside `slot`, for the post-combat screen. `host`
# is what the controller parks on and what a boss card opens over.
static func embed(host: Node, slot: Container, tier_name: String, bosses: Array = []) -> BossNoticeModal:
	var modal := BossNoticeModal.new()
	modal._tier_name = tier_name
	modal._bosses = bosses
	modal._slot = slot
	modal._card_host = host
	modal.set_anchors_preset(Control.PRESET_TOP_LEFT)
	modal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(modal)
	modal._build()
	return modal


func _build() -> void:
	var embedded: bool = _slot != null
	if embedded:
		_panel = PanelContainer.new()
		_panel.add_theme_stylebox_override("panel",
			UITheme.panel_box(UITheme.PANEL, ACCENT, 10, 0, 1))
		_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_slot.add_child(_panel)
	else:
		# No click-outside-to-close: the whole point is that this one is read.
		_panel = ModalScaffold.build_panel(self, ACCENT, Callable(), PANEL_SIZE)
		_panel.custom_minimum_size = Vector2(PANEL_SIZE.x, 0)
		_panel.size = Vector2(PANEL_SIZE.x, 0)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	_panel.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	margin.add_child(root)

	var title := Label.new()
	title.text = "⚠   BOSS INCOMING   ⚠"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", UITheme.FONT_HEAD if embedded else UITheme.FONT_DISPLAY)
	title.add_theme_color_override("font_color", ACCENT)
	root.add_child(title)

	var sub := Label.new()
	sub.text = ("The next bodies to walk on step the run up to %s: the board grows a column and a row, and a boss walks on with them."
		% _tier_name) if _tier_name != "" else \
		"The next bodies to walk on bring a boss with them."
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	sub.add_theme_color_override("font_color", UITheme.TEXT)
	root.add_child(sub)

	var portraits: Control = _portrait_row()
	if portraits != null:
		root.add_child(portraits)

	for line in [
		"A boss takes no damage from bombs — its goal is the only way it comes off the board.",
		"It lands with the next spawn, whichever comes first: taking a game, a lost run's spawn, or the end of a game.",
		"It is no card's enemy, so Scramble, Bash and Transmute cannot send it back.",
	]:
		var l := Label.new()
		l.text = "•  " + line
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
		l.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		root.add_child(l)

	# THE BANNER HAS NO BUTTON. As a popup this is the only thing on screen and
	# "Face it" is how it comes down; on the post-combat screen it is one section
	# among several, and the screen's own way out is the acknowledgement — a second
	# button that dismisses only part of the page would be a worse answer.
	if embedded:
		return

	var go := Button.new()
	go.text = "Face it"
	go.custom_minimum_size = Vector2(0, 42)
	go.add_theme_font_size_override("font_size", UITheme.FONT_SUB)
	go.add_theme_stylebox_override("normal", UITheme.flat(ACCENT.lerp(UITheme.BG, 0.55), 8, 8, 2, ACCENT))
	go.add_theme_stylebox_override("hover", UITheme.flat(ACCENT.lerp(UITheme.BG, 0.35), 8, 8, 2, ACCENT))
	go.add_theme_stylebox_override("focus", UITheme.flat(ACCENT.lerp(UITheme.BG, 0.35), 8, 8, 2, ACCENT))
	go.add_theme_color_override("font_color", ACCENT.lerp(Color.WHITE, 0.5))
	go.pressed.connect(close)
	root.add_child(go)
	UITheme.focus_soon(go)


# The bosses on the table, once each — the same boss can stand on two cards, and
# printing it twice would read as two of them. Null when the roster gave us no art
# to show, so the popup stays tight rather than keeping an empty row.
func _portrait_row() -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	var seen: Dictionary = {}
	for b in _bosses:
		var boss: GoalEnemyData = b
		if boss == null or boss.image == null or seen.has(boss.id):
			continue
		seen[boss.id] = true
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", UITheme.GAP_HAIR)
		var art_px: int = EMBED_ART_PX if _slot != null else ART_PX
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", UITheme.flat(UITheme.BG, 6, 4, 1, ACCENT))
		frame.add_child(UITheme.crisp_tex(boss.image, art_px))
		# The portrait OPENS. This popup is the first the player hears of these
		# three, and "what does it want, and how hard does it hit" is the question
		# it raises and used to refuse to answer — so the portrait opens the same
		# card a click on the battlefield opens, read-only. A transparent button
		# over the frame rather than a Button holding the art: PanelContainer
		# stretches every child to its content rect, so the overlay covers the
		# portrait exactly and the art keeps sizing the tile.
		var hit := Button.new()
		hit.flat = true
		hit.focus_mode = Control.FOCUS_NONE
		hit.tooltip_text = "%s — what it wants, and what it hits for" % boss.display_name
		hit.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		hit.add_theme_stylebox_override("hover",
			UITheme.flat(Color(1, 1, 1, 0.10), 6, 0, 2, ACCENT.lerp(Color.WHITE, 0.45)))
		hit.add_theme_stylebox_override("pressed",
			UITheme.flat(Color(1, 1, 1, 0.16), 6, 0, 2, ACCENT))
		hit.pressed.connect(_inspect.bind(boss))
		frame.add_child(hit)
		col.add_child(frame)
		var name_lbl := Label.new()
		name_lbl.text = boss.display_name
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_lbl.custom_minimum_size = Vector2(art_px + 12, 0)
		name_lbl.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		name_lbl.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		col.add_child(name_lbl)
		row.add_child(col)
	if row.get_child_count() == 0:
		# Nobody had art, so the row is not wanted — and nothing else holds it, so
		# it is freed here or never (an orphan per boss notice, the play bot).
		row.free()
		return null
	return row


# Open the ordinary enemy card on one of the bosses, over this popup rather than
# instead of it — the notice is still waiting to be acknowledged underneath, and
# reading a boss is not answering it.
#
# The card is built for a body ON THE BOARD, so it is handed the same shape of
# entry the stack holds: instance 0 (no body has been spawned yet — this boss is
# a threat on a card the player has not picked) and the health it will have when
# one is. Instance 0 is also what keeps the card read-only: Push and Bomb are
# aimed at an instance, and the card offers neither without one.
#
# Public so a headless test can open it without a click.
func inspect_boss(boss: GoalEnemyData) -> EnemyInfoCard:
	if boss == null:
		return null
	var card := EnemyInfoCard.new()
	# Over whatever is actually on screen: this modal when it IS the screen, and the
	# host page when this is a banner parked on one.
	if _card_host != null and is_instance_valid(_card_host):
		_card_host.add_child(card)
	else:
		add_child(card)
	card.setup({
		"instance": 0, "enemy": boss,
		"health": GameLoop2.effective_health(boss),
		"col": GameLoop2.offgrid_col(), "row": 0, "statuses": {},
	}, GameLoop2.offgrid_col(),
		"not on the board — it stands on one of the games you are about to be offered")
	return card


func _inspect(boss: GoalEnemyData) -> void:
	inspect_boss(boss)


# Public so a headless test can dismiss it without a click.
func close() -> void:
	if _done:
		return
	_done = true
	finished.emit()
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	else:
		queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	close()
