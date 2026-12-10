class_name RateGameModal
extends Control

# Opt-in game rating prompt. It NEVER opens itself: the only ways in are the
# "★ Rate this game" button on the HAUL SCREEN — beside the cover of the game
# that just ended (PostCombatScreen) — and the "★ Rate <game>" button the
# select screen keeps for the game you last reported. The player picks a score
# (1-10); notes are optional. When the game was rated on a previous run the
# fields come in pre-filled so the player updates rather than starts over. A
# "Maybe later" button dismisses without rating.
#
# THE SCORE AND THE TIER ARE TWO STEPS, NOT ONE. Confirming records the score and
# leaves the player where they were; "★ Rank it" records the same score and asks
# the host to open the tier list on this game so it can be put in a row while it
# is still fresh. Both emit the SAME `submitted` signal — the difference is what
# `wants_ranking()` answers afterwards — so a caller that does not care about the
# board (the tier-list screen's own editor, which is already looking at it) needs
# no extra wiring, and one that does reads one bool.
#
# Built entirely in code (no scene dependency) and runs PROCESS_MODE_ALWAYS so
# it keeps working if the tree is paused behind it. Emits `submitted(score,
# notes)` on confirm or `dismissed` on skip; the caller persists via TierList
# and frees this modal.

signal submitted(score: int, notes: String)
signal dismissed

const ACCENT := Color(1.0, 0.7, 0.25)

var _game_id: StringName = &""
var _score: int = 0
# Set by the "★ Rank it" button just before `submitted` goes out. Read with
# wants_ranking() from inside the handler — the modal is normally freed there,
# so it is answered while the node is still alive.
var _rank_now: bool = false
var _offer_ranking: bool = true
var _notes_edit: TextEdit
var _confirm_btn: Button
var _rank_btn: Button
var _score_label: Label
var _score_buttons: Array[Button] = []
var _panel: PanelContainer
var _cover: TextureRect

# The panel's height when there is room for it, and the least the cover gives way
# to when there is not.
const PANEL_SIZE := Vector2(600, 668)
const COVER_H := 172.0
const COVER_MIN_H := 96.0

# Deferred-build state. The caller builds the modal, wires its `submitted`
# signal, and only then adds it to the tree, so setup() can run before we're
# in the tree. Centring the panel needs a valid viewport size, so we stash the
# inputs and defer the actual build to _ready() (guaranteed in-tree, full-rect).
# Building eagerly here used to lay the panel out against a zero-size rect,
# which left it stranded in the top-left corner.
var _gd: GameData = null
var _existing: Dictionary = {}
var _built: bool = false

# Safe to call before or after the node enters the tree. `gd` may be null (we
# fall back to the id).
# `offer_ranking` is whether the "★ Rank it on the tier list" button is drawn at
# all. It is false for exactly one caller — the tier-list screen's own editor,
# which is already looking at the board, so a button offering to take you there
# would be a button that appears to do nothing.
func setup(game_id: StringName, gd: GameData, offer_ranking: bool = true) -> void:
	_game_id = game_id
	_gd = gd
	_offer_ranking = offer_ranking
	_existing = TierList.get_rating(game_id)
	if not _existing.is_empty():
		_score = int(_existing.get("score", 0))
	if is_inside_tree() and not _built:
		_built = true
		_build_ui(_gd, _existing)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	top_level = true
	# Offsets as well as anchors: set_anchors_preset keeps the existing offsets, so a
	# modal built in code stayed 0x0 — which meant the dim never covered anything and
	# MOUSE_FILTER_STOP had no rect to swallow clicks with, leaving the screen behind
	# it live while the prompt was open.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Build now if setup() ran before we entered the tree.
	if not _built:
		_built = true
		_build_ui(_gd, _existing)

func _build_ui(gd: GameData, existing: Dictionary) -> void:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.75)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	# Centre the panel with an absolute position from the viewport size — the
	# same approach RewardScreen/CardRewardScreen use. We're guaranteed to be in
	# the tree here (build is deferred to _ready), so get_viewport_rect() is
	# valid. Anchors against our own rect proved fragile when this modal was
	# built before being sized, which dumped the panel in the top-left corner.
	# Tall enough for the box-art cover below without the panel outgrowing the
	# position computed here (a 720p viewport still leaves a margin top and bottom).
	# The second way out ("★ Rank it on the tier list") is a whole button row more
	# than this panel used to carry, and 720p is only 720: the cover and the notes
	# box each gave up a little rather than the panel growing past the window.
	# Placed by _fit_panel once it is filled: in the room BELOW the run's header
	# bar (ModalScaffold.free_rect), which is opaque and drawn over every gameplay
	# window. Centred on the whole window, a 668px panel on a 720 one started at
	# 26px, under a ~62px bar: the bot photographed it with no top edge, "Rate this
	# game" pressed against the bar (session VJ, 10 Dec 2026).
	var panel := PanelContainer.new()
	_panel = panel
	add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	margin.add_child(vbox)

	var game_name := String(_game_id)
	if gd != null:
		game_name = gd.display_name

	var title := Label.new()
	title.text = ("Update your rating" if not existing.is_empty() else "Rate this game")
	title.add_theme_font_size_override("font_size", UITheme.FONT_TITLE_LG)
	title.add_theme_color_override("font_color", ACCENT)
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = game_name
	subtitle.add_theme_font_size_override("font_size", UITheme.FONT_HEAD)
	subtitle.add_theme_color_override("font_color", Color(0.9, 0.92, 1.0))
	vbox.add_child(subtitle)

	# The cover at box-art scale, so the game being scored is unmistakable.
	if gd != null and gd.cover_image != null:
		var cover := TextureRect.new()
		_cover = cover
		cover.texture = gd.cover_image
		cover.custom_minimum_size = Vector2(0, COVER_H)
		cover.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		UITheme.attach_tier_badge(cover, gd.id)
		vbox.add_child(cover)

	_score_label = Label.new()
	_score_label.add_theme_font_size_override("font_size", UITheme.FONT_SUB)
	vbox.add_child(_score_label)

	# 1-10 as ten toggle-ish buttons.
	var score_row := HBoxContainer.new()
	score_row.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
	vbox.add_child(score_row)
	for n in range(1, 11):
		var b := Button.new()
		b.text = str(n)
		b.custom_minimum_size = Vector2(44, 40)
		b.toggle_mode = true
		b.pressed.connect(_on_score_pressed.bind(n))
		score_row.add_child(b)
		_score_buttons.append(b)

	var notes_label := Label.new()
	notes_label.text = "Notes (optional)"
	notes_label.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	notes_label.add_theme_color_override("font_color", Color(0.8, 0.82, 0.88))
	vbox.add_child(notes_label)

	_notes_edit = TextEdit.new()
	_notes_edit.custom_minimum_size = Vector2(0, 96)
	_notes_edit.placeholder_text = "What did you think?"
	_notes_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not existing.is_empty():
		_notes_edit.text = String(existing.get("notes", ""))
	_notes_edit.text_changed.connect(_update_confirm_enabled)
	vbox.add_child(_notes_edit)

	var button_row := HBoxContainer.new()
	button_row.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	vbox.add_child(button_row)

	var skip_btn := Button.new()
	skip_btn.text = "Maybe later"
	skip_btn.custom_minimum_size = Vector2(0, 44)
	skip_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skip_btn.pressed.connect(_on_dismiss)
	button_row.add_child(skip_btn)

	_confirm_btn = Button.new()
	_confirm_btn.text = "Confirm"
	_confirm_btn.custom_minimum_size = Vector2(0, 44)
	_confirm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_confirm_btn.pressed.connect(_on_confirm)
	button_row.add_child(_confirm_btn)

	# The second door out, on its own line because it is the longer sentence and a
	# third button in that row squeezed all three below their labels. It saves
	# exactly what Confirm saves — the only difference is that the host is asked
	# for the board afterwards.
	if not _offer_ranking:
		_refresh_score_buttons()
		_update_confirm_enabled()
		_fit_panel()
		return
	_rank_btn = Button.new()
	_rank_btn.text = "★  Rank it on the tier list"
	_rank_btn.custom_minimum_size = Vector2(0, 44)
	_rank_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rank_btn.tooltip_text = "Save this score and open the tier list on %s." % game_name
	_rank_btn.add_theme_color_override("font_color", ACCENT)
	_rank_btn.pressed.connect(_on_rank)
	vbox.add_child(_rank_btn)

	_refresh_score_buttons()
	_update_confirm_enabled()
	_fit_panel()

# THE PANEL IN THE ROOM IT HAS: as tall as PANEL_SIZE where that fits below the
# header, shorter where it does not — the notes box (EXPAND_FILL) gives way first,
# the cover after it, never under COVER_MIN_H — and centred in that room.
func _fit_panel() -> void:
	if _panel == null:
		return
	var free: Rect2 = ModalScaffold.free_rect(self)
	var room: float = free.size.y - 2.0 * UITheme.GAP
	_panel.custom_minimum_size = Vector2(PANEL_SIZE.x, 0.0)
	var need: float = _panel.get_combined_minimum_size().y
	if need > room and _cover != null:
		_cover.custom_minimum_size.y = maxf(COVER_MIN_H, COVER_H - (need - room))
		need = _panel.get_combined_minimum_size().y
	var h: float = maxf(need, minf(PANEL_SIZE.y, room))
	_panel.custom_minimum_size = Vector2(PANEL_SIZE.x, h)
	_panel.size = _panel.custom_minimum_size
	_panel.position = free.position + (free.size - _panel.size) / 2.0
	_panel.position.y = maxf(free.position.y, _panel.position.y)

func _on_score_pressed(n: int) -> void:
	_score = n
	_refresh_score_buttons()
	_update_confirm_enabled()

func _refresh_score_buttons() -> void:
	for i in _score_buttons.size():
		_score_buttons[i].button_pressed = (i + 1 == _score)
	if _score >= 1:
		_score_label.text = "Score: %d / 10" % _score
		_score_label.add_theme_color_override("font_color", ACCENT)
	else:
		_score_label.text = "Pick a score (1-10)"
		_score_label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))

func _update_confirm_enabled(_unused := "") -> void:
	# Notes are optional now; only a score is needed to confirm.
	_confirm_btn.disabled = _score < 1
	if _rank_btn != null:
		_rank_btn.disabled = _score < 1

# Whether the player asked for the tier list as well as the score. Answered from
# inside a `submitted` handler; false for a plain Confirm and for a modal that
# was dismissed.
func wants_ranking() -> bool:
	return _rank_now

func _on_confirm() -> void:
	if _score < 1:
		return
	emit_signal("submitted", _score, _notes_edit.text.strip_edges())

func _on_rank() -> void:
	if _score < 1:
		return
	_rank_now = true
	emit_signal("submitted", _score, _notes_edit.text.strip_edges())

func _on_dismiss() -> void:
	emit_signal("dismissed")
