class_name EnemyInfoCard
extends Control

# EnemyInfoCard — the click-to-inspect card for one enemy on the battlefield: a
# dimmed full-screen backdrop, large art, and the enemy's goal / type / tier /
# stats laid out in readable blocks, plus the combat verbs aimed at that enemy so
# you can act straight from the card you are reading.
#
# It mounts on the SCREEN rather than inside the board, because the board lives in
# a scrolling page and the card has to cover all of it. The host adds it, calls
# setup(), and spends the Push / Bomb charge when the card asks:
#
#     var card := EnemyInfoCard.new()
#     card.push_requested.connect(push_follower)
#     add_child(card)
#     card.setup(entry, col)

# The player used a combat verb from the card; the host owns the charge.
signal push_requested(instance: int)
signal bomb_requested(instance: int)
# The card dismissed itself (close button, backdrop click, or a verb firing).
signal closed

var _closing: bool = false

# Fill the card in for one enemy. `col` is its FRONT column (offgrid_col() for an
# off-field body). Call once, right after adding the card to the screen it should
# cover.
#
# There used to be an `is_current` flag here for "the enemy of the game being
# played", which could be read but not pushed or bombed. No body is that any more
# (GameLoop2.arrivals) — every card offers both verbs.
#
# `position_note` replaces the Position line for an enemy that is not on the board
# at all — the boss notice reads one off an OFFERED CARD, where "waiting for room"
# would be a lie about a body that does not exist yet.
func setup(entry: Dictionary, col: int, position_note: String = "") -> void:
	var e: GoalEnemyData = entry.get("enemy")
	if e == null:
		queue_free()
		return
	var accent: Color = BattlefieldView.threat_color(col, e.is_boss())
	var instance: int = int(entry.get("instance", 0))

	# Full-screen dimmer; clicking outside the card closes it. The OFFSETS have to be
	# set along with the anchors: setup() runs once the card is already in the tree,
	# where anchors alone preserve the node's current (zero) rect.
	var overlay: Control = self
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(dim)
	overlay.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed:
			close())

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(520, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_theme_stylebox_override("panel", UITheme.flat(UITheme.PANEL, 14, 0, 2, accent))
	center.add_child(card)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", UITheme.GAP_NONE)
	card.add_child(body)

	# Header band, tinted by threat (front column red, boss orange).
	var header := PanelContainer.new()
	header.add_theme_stylebox_override("panel", UITheme.flat(accent.lerp(UITheme.BG, 0.72), 12, 14, 0))
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	header.add_child(head_row)
	var title := Label.new()
	# The BODY's name — a phase can be somebody else (the Coven's second is the
	# Tormentor, §7.6).
	title.text = ("☠  " if e.is_boss() else "") + GameLoop2.entry_name(entry)
	title.add_theme_font_size_override("font_size", UITheme.FONT_TITLE_LG)
	title.add_theme_color_override("font_color", accent.lerp(Color.WHITE, 0.5))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
	close_btn.pressed.connect(close)
	head_row.add_child(close_btn)
	body.add_child(header)

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	var pad := MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		pad.add_theme_constant_override(side, 16)
	pad.add_child(inner)
	body.add_child(pad)

	# Art beside the headline stats.
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", UITheme.GAP_SECTION)
	var art_frame := PanelContainer.new()
	art_frame.add_theme_stylebox_override("panel", UITheme.flat(UITheme.BG, 10, 8, 1, accent.lerp(UITheme.BG, 0.4)))
	art_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# THE PHASE'S portrait (§7.6) — a multi-phase boss is several pictures of one
	# sheet row, and the card has to show the body actually standing there.
	var art := UITheme.crisp_tex(GameLoop2.entry_image(entry), 132)
	art_frame.add_child(art)
	top.add_child(art_frame)

	var stat_col := VBoxContainer.new()
	stat_col.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	stat_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var hp: int = int(entry.get("health", e.health))
	# The ceiling only when the body is not sitting at it (docs/potions-design.md
	# §4.6) — chipped by a bomb, or GROWN by a thrown Fruit Juice, which is the one
	# thing in the game that moves it.
	var ceiling: int = GameLoop2.entry_max_health(entry)
	var hp_note: String = "%s to defeat" % [Plural.count(hp, "goal")]
	if hp < ceiling:
		hp_note = "%d of %d goals to defeat" % [hp, ceiling]
	stat_col.add_child(_stat_row("♥", "Health", hp_note, Color(1.0, 0.5, 0.5)))
	# Damage as it stands, with the authored number in brackets when a status has
	# moved it (§13.4). Both, because "⚔4" alone tells you what is coming and
	# "⚔4 (2 base)" tells you WHY — and why is what decides whether bombing the
	# body or clearing the Strength off it is the better move.
	var dmg: int = GameLoop2.enemy_damage(entry)
	var dmg_note: String = "%d per game, from the front" % dmg
	if GameLoop2.is_rift_body(entry):
		# Off a rift (docs/rifts-design.md §6): doubled, and it stays doubled.
		dmg_note += "  (×%d — it came through a rift)" % GameLoop2.RIFT_MULT
	elif dmg != GameLoop2.base_damage(e):
		# Before statuses, but WITH the run's Fracture: that is part of what this
		# enemy is on this run, not something that happened to it.
		dmg_note += "  (%d before statuses)" % GameLoop2.base_damage(e)
	var dmg_row: Control = _stat_row("⚔", "Damage", dmg_note, Color(1.0, 0.8, 0.35))
	Cosmetics.as_damage(dmg_row.get_child(0))   # this ⚔ is damage
	stat_col.add_child(dmg_row)
	# Shields only when it has some to spend: a body with none is the normal case
	# and a "🛡 Shield: 0" row on every card is a line of noise per enemy.
	var shield: int = GameLoop2.enemy_shield(entry)
	if shield > 0:
		stat_col.add_child(_stat_row("🛡", "Shield",
			"absorbs the next %d damage" % shield, Color(0.62, 0.78, 0.95)))
	stat_col.add_child(_stat_row("◎", "Position",
		position_note if position_note != "" else _position_text(entry, col), accent))
	# PUSHED INTO YOU WHEN THIS GAME ENDS (GameLoop2.push_targets) — the reason its
	# outline on the board is red. "May" when the push could land on another lane
	# just as short, since the game picks among those at random.
	var pushed: Array = GameLoop2.push_targets() if GameLoop2.game_in_play else []
	if pushed.has(int(entry.get("instance", 0))):
		var sure: bool = pushed.size() == 1
		stat_col.add_child(_stat_row("⚠", "Pushed",
			"%s pushed into you when this game ends, and attacks for %d" % [
				"will be" if sure else "may be", GameLoop2.enemy_damage(entry)],
			UITheme.DANGER))
	if e.footprint_rows() > 1 or e.footprint_cols() > 1:
		stat_col.add_child(_stat_row("▦", "Size", _size_text(e), UITheme.TEXT_DIM))
	# WHICH BODY OF ITSELF THIS IS (§7.6). Only for a boss authored with phases —
	# every other enemy has exactly one, and a "phase 1 of 1" row on all of them is
	# a line of noise per card.
	var phase: String = GameLoop2.phase_note(entry)
	if phase != "":
		# ↻ and not a fresh symbol: the shipped glyph subsets carry what the source
		# already draws (tools/build_glyph_font.py), this file already uses it, and
		# "it comes back round" is what a phase is.
		# What brings the next one: a ritual counting this body's turns, or a
		# death Undying pays back.
		var ritual: String = BattlefieldView.ritual_text(entry)
		var next: String = ritual if ritual != "" else (
			"Undying brings the next" if GameLoop2.entry_has_ability(entry, &"undying")
			else "this is its last")
		stat_col.add_child(_stat_row("↻", "Phase",
			"%s — each one carries its own goal. %s" % [phase, next],
			Color(0.86, 0.66, 1.0)))
	var stun: int = GameLoop2.stun_stacks(entry)
	if stun > 0:
		# A stun costs one TURN, and a turn is what a lost run buys the board (§3.2)
		# — so a stun is a lost run this body sits out, wherever you stand.
		#
		# THE ROW SURVIVED STUN BECOMING A STATUS (§13.2) and its snowflake did not. The
		# status strip above already says "Stun 2"; what it cannot say is what two
		# stacks are WORTH against this board, which is the only reason this row is
		# here. It wears the status's own art rather than a symbol of its own, so
		# the two places Stun appears on this card are recognisably the same thing.
		var worth: String = "sits out your next %s" % [Plural.count(stun, "lost run")]
		var sd: StatusData = Data.get_status(&"stun")
		stat_col.add_child(_stat_row_art(Cosmetics.status_art(sd),
			sd.display_name if sd != null else "Stun", worth, Color(0.6, 0.8, 1.0)))
	top.add_child(stat_col)
	inner.add_child(top)

	# Type / tier / source chips.
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	chips.add_child(_chip(String(e.game_type).capitalize(), UITheme.ACCENT))
	chips.add_child(_chip("Tier %s" % RunDifficulty.tier_name(int(e.difficulty)), UITheme.GOLD))
	if e.is_boss():
		chips.add_child(_chip("BOSS", Color(0.95, 0.55, 0.2)))
	if String(e.tag) != "":
		chips.add_child(_chip(String(e.tag), UITheme.TEXT_DIM))
	inner.add_child(chips)

	# THE ABILITIES (§7.6), spelled out. The board's ⚠ says a body has one and its
	# hover names them in a line each; this is the place a player has already
	# stopped to read, so each gets its own row with the sentence the sheet wrote,
	# arguments filled in.
	#
	# Off the ENTRY and not the resource, which is the whole reason this reads
	# correctly for a summoned body: the Illusion an Obscura hands its copies was
	# never authored on them, and a card built from the sheet would show an
	# ordinary enemy carrying an ordinary goal — exactly the thing the player must
	# not be allowed to believe about an illusion.
	var abilities: Array = GameLoop2.ability_lines(entry)
	if not abilities.is_empty():
		var wrap := PanelContainer.new()
		wrap.add_theme_stylebox_override("panel", UITheme.flat(
			UITheme.BG, 8, 10, 1, ABILITY_TINT.lerp(UITheme.BG, 0.55)))
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", UITheme.GAP_SNUG)
		var hdr := Label.new()
		hdr.text = "ABILITIES"
		hdr.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		hdr.add_theme_color_override("font_color", ABILITY_TINT)
		box.add_child(hdr)
		for row in abilities:
			box.add_child(_ability_row(row))
		wrap.add_child(box)
		inner.add_child(wrap)

	# Statuses riding this body (§13) — art, name and stack count, on their own row
	# rather than crammed into the chip strip, because the card is where a player
	# comes to actually READ what is on an enemy. Tinted by what their ENEMY side
	# does rather than by Buff/Debuff: a `clause` tightened this enemy's goal and is
	# bad news, a `bonus` is free reward. That is the opposite reading from the
	# player's own strip, which is the point.
	var statuses: Array = GameLoop2.enemy_statuses(entry)
	if not statuses.is_empty():
		# …and a BOSS says which of them it is ignoring (§7.1). An `instead` buys
		# nothing on a boss, and a chip that reads like a way out on the one body
		# that has none is the worst place in the run to be vague.
		var dead: Dictionary = {}
		for row in GameLoop2.nullified_alternatives_for(entry):
			var sd: StatusData = row["status"]
			if sd != null:
				dead[sd.id] = true
		var strip := HBoxContainer.new()
		strip.add_theme_constant_override("separation", UITheme.GAP)
		for row in statuses:
			var st: StatusData = row["status"]
			strip.add_child(_status_chip(st, int(row["stacks"]),
				st != null and dead.has(st.id), int(row.get("games", 0)),
				GameLoop2.answered_any_time(entry)))
		inner.add_child(strip)

	# The goal — the thing you actually have to do — gets its own panel.
	if GameLoop2.entry_goal(entry) != "":
		var goal_wrap := PanelContainer.new()
		goal_wrap.add_theme_stylebox_override("panel", UITheme.flat(UITheme.BG, 8, 12, 1, UITheme.GOLD.lerp(UITheme.BG, 0.55)))
		var goal_box := VBoxContainer.new()
		goal_box.add_theme_constant_override("separation", UITheme.GAP_HAIR)
		var goal_hdr := Label.new()
		goal_hdr.text = "GOAL  (%s)" % String(GameLoop2.entry_goal_type(entry)).capitalize()
		goal_hdr.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
		goal_hdr.add_theme_color_override("font_color", UITheme.GOLD)
		goal_box.add_child(goal_hdr)
		var goal_txt := Label.new()
		# THE GOAL'S OWN SENTENCE. It used to be the LIVE line — every clause a
		# status had ANDed onto it, run together in one colour — with the way out
		# repeated underneath as its own row. Every part of that is now a row
		# (below), so the line above them is the goal and only the goal: a sentence
		# that carried its own add-ons and then listed some of them again was saying
		# the same thing twice and colouring neither.
		goal_txt.text = GameLoop2.entry_goal(entry)
		goal_txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		goal_txt.custom_minimum_size = Vector2(460, 0)
		goal_txt.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
		goal_box.add_child(goal_txt)
		# WHAT THE STATUSES ADDED, one row each and coloured by which way it cuts
		# (§13, UITheme.addon_row): red for a condition added to the goal — a buff on
		# this body, a clause on the player — and green for one offered, which is the
		# way out a Burn opens and the optional bonus hanging off it. Both were gold
		# before, which is the colour this card uses for the goal itself, so the one
		# line saying the goal need not be done at all read like part of it.
		for addon in GameLoop2.goal_addons_for(entry):
			goal_box.add_child(UITheme.addon_row(addon, 460.0))
		goal_wrap.add_child(goal_box)
		inner.add_child(goal_wrap)

	if e.source_game != "":
		var src := Label.new()
		src.text = "From %s" % e.source_game
		src.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
		src.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		inner.add_child(src)

	# Combat verbs, aimed at this enemy. Every enemy — nothing on the board is
	# exempt from them now.
	if instance > 0:
		inner.add_child(HSeparator.new())
		var acts := HBoxContainer.new()
		acts.add_theme_constant_override("separation", UITheme.GAP)
		var can_push: bool = GameState.push > 0 and GameLoop2.can_push(instance)
		var pb := Button.new()
		pb.text = "💨  Push back a column (%d)" % GameState.push
		pb.disabled = not can_push
		# The card's button is the BACK push only — the shorthand for the common
		# case. The other three directions are aimed on the board itself, where the
		# arrows can sit against the body they'd move (BattlefieldView's push mode).
		pb.tooltip_text = ("The column behind is full — no room to shove it back."
			if (GameState.push > 0 and not can_push)
			else "Buys the games it takes to close back in.\nTo shove it forward or across a lane instead, use 💨 Push under your portrait on the board.")
		pb.pressed.connect(func():
			push_requested.emit(instance)
			close())
		acts.add_child(pb)
		# Bosses can be bombed too — they just take no damage from it (the reason to
		# spend one is the tile a bomb leaves, §17). GameLoop2.bomb_hint says which.
		var bb := Button.new()
		bb.text = "✸  Bomb (%d)" % GameState.bombs
		bb.disabled = GameState.bombs <= 0
		bb.tooltip_text = GameLoop2.bomb_hint(e)
		bb.pressed.connect(func():
			bomb_requested.emit(instance)
			close())
		acts.add_child(bb)
		inner.add_child(acts)

# Dismiss the card. Safe to call twice — the second call is a no-op.
func close() -> void:
	if _closing:
		return
	_closing = true
	closed.emit()
	queue_free()

# One "icon — label — value" row in the info card's stat column.
# `_stat_row` with a PICTURE in the icon slot rather than a glyph — the shape a row
# takes when the thing it is about has art of its own (a status). Falls back to the
# plain row when the art is missing, so a status that ships without a file is a row
# with a blank gutter rather than a row that is not there.
func _stat_row_art(art: Texture2D, label: String, value: String,
		color: Color) -> Control:
	var row: Control = _stat_row("", label, value, color)
	if art != null:
		var slot: Label = row.get_child(0) as Label
		var pic: TextureRect = UITheme.crisp_tex(art, 16)
		pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(pic)
		row.move_child(pic, 0)
		slot.custom_minimum_size = Vector2(6, 0)
	return row

func _stat_row(icon: String, label: String, value: String, color: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP)
	var ico := Label.new()
	ico.text = icon
	ico.add_theme_font_size_override("font_size", UITheme.FONT_SUB)
	ico.add_theme_color_override("font_color", color)
	ico.custom_minimum_size = Vector2(22, 0)
	row.add_child(ico)
	var name_lbl := Label.new()
	name_lbl.text = label
	name_lbl.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	name_lbl.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	name_lbl.custom_minimum_size = Vector2(76, 0)
	row.add_child(name_lbl)
	var val := Label.new()
	val.text = value
	val.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(val)
	return row

# One ability: its name, and the sentence it prints with its arguments filled in.
# The type ("Attack", "Death", "Movement") rides along as a small chip, because it
# is the one thing about an ability a player can generalise from — a `death`
# ability is something that happens if you kill it, which is a different kind of
# planning from an `attack` one.
const ABILITY_TINT := Color(1.0, 0.78, 0.28)

func _ability_row(row: Dictionary) -> Control:
	var ad: AbilityData = row["ability"]
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	var mark := Label.new()
	mark.text = "⚠"
	mark.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	mark.add_theme_color_override("font_color", ABILITY_TINT)
	head.add_child(mark)
	var name_lbl := Label.new()
	name_lbl.text = String(row["name"])
	name_lbl.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	name_lbl.add_theme_color_override("font_color", ABILITY_TINT.lerp(Color.WHITE, 0.35))
	head.add_child(name_lbl)
	if String(ad.kind) != "":
		head.add_child(_chip(String(ad.kind).capitalize(), UITheme.TEXT_DIM))
	col.add_child(head)
	var what := Label.new()
	what.text = String(row["text"])
	what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	what.custom_minimum_size = Vector2(440, 0)
	what.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	what.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	col.add_child(what)
	return col

func _chip(text: String, color: Color) -> Control:
	var wrap := PanelContainer.new()
	wrap.add_theme_stylebox_override("panel", UITheme.flat(color.lerp(UITheme.BG, 0.72), 6, 6, 1, color.lerp(UITheme.BG, 0.35)))
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	l.add_theme_color_override("font_color", color.lerp(Color.WHITE, 0.35))
	wrap.add_child(l)
	return wrap

# One status riding this enemy (§13): its art, its name and stack count, and the
# live line it adds — spelled out here rather than left to a hover, because the
# card is the place a player has already stopped to read.
const STATUS_ART := 28

func _status_chip(status: StatusData, stacks: int, nullified: bool = false,
		games: int = 0, any_time: bool = false) -> Control:
	# A nullified way-out never reads as good news, whatever side it is on (§7.1).
	var good: bool = status.is_bonus(StatusData.ENEMY) and not nullified
	var tint: Color = UITheme.GOLD if good else UITheme.DANGER
	var wrap := PanelContainer.new()
	wrap.add_theme_stylebox_override("panel",
		UITheme.flat(tint.lerp(UITheme.BG, 0.80), 6, 5, 1, tint.lerp(UITheme.BG, 0.35)))
	wrap.tooltip_text = status.tooltip_for(StatusData.ENEMY, stacks, nullified, games, any_time)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	wrap.add_child(row)
	if status.image != null:
		# The clock in the corner for a borrowed status, exactly as the board's pips
		# draw it — the card and the pip are the same status and must not disagree
		# about whether it is going away.
		var art := UITheme.timed_art(Cosmetics.status_art(status), STATUS_ART, games > 0)
		art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(art)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_NONE)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(col)
	var name_lbl := Label.new()
	name_lbl.text = "%s %d" % [status.display_name, stacks]
	name_lbl.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	name_lbl.add_theme_color_override("font_color", tint.lerp(Color.WHITE, 0.35))
	col.add_child(name_lbl)
	var what := Label.new()
	if nullified:
		# The whole reason this chip is drawn at all: the stacks are on the body,
		# and what they would have bought is not available on this one.
		what.text = "nullified — a boss comes off the board on its goal alone"
	elif status.is_alternative(StatusData.ENEMY):
		what.text = "or instead: %s" % status.alternative_text(StatusData.ENEMY, stacks, any_time)
	elif good:
		what.text = status.objective_text(StatusData.ENEMY, stacks, any_time)
	else:
		what.text = "goal also needs: %s" % status.clause_text(StatusData.ENEMY, stacks, any_time)
	what.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	what.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	what.custom_minimum_size = Vector2(330, 0)
	col.add_child(what)
	return wrap

# Plain-language description of where an enemy stands and what that means. `col`
# is its FRONT column — the leading edge is what decides when it strikes, so a
# wide body reads as closer than its left-hand corner alone would suggest.
func _position_text(entry: Dictionary, col: int) -> String:
	if col >= GameLoop2.offgrid_col():
		return "off field — waiting for room on the board"
	# The countdown lives here and on the hover, never over the body (§7.4): a
	# lost run is the only thing that moves the board, so it is counted in those.
	return "row %d, column %d — %s" % [int(entry.get("row", 0)) + 1, col,
		GameLoop2.strike_countdown_text(entry)]

# How much board an enemy takes up, spelled out for the info card.
func _size_text(e: GoalEnemyData) -> String:
	var cells: int = e.footprint_cells().size()
	var box: String = "%d x %d" % [e.footprint_rows(), e.footprint_cols()]
	if cells == e.footprint_rows() * e.footprint_cols():
		return "%s — %s of the board" % [box, Plural.count(cells, "cell")]
	# A shaped body (an L) fills fewer cells than its box; say so, since the gap
	# is a real hole other enemies can stand in.
	var raw: String = String(e.size)
	var space: int = raw.find(" ")
	var shape: String = raw.substr(space + 1) if space >= 0 else ""
	return "%s %s — %d cells, the rest is a gap" % [box, shape, cells]
