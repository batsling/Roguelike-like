class_name ReportChecklist
extends RefCounted

# The checklist half of the overworld's stage — the left column, in both of its
# states.
#
# WHILE CHOOSING it is the STANDING list (populate_standing): the goals already
# on you, read-only, because there is nothing to report until a game is in play.
# WHILE PLAYING it is the REPORT step (populate_play_panel): the same list grown
# tick boxes, plus the launch and rate buttons, which is what the honour system
# is actually made of.
#
# It also owns the pairing between a checklist row and a body on the board —
# they are the same fact written twice, and lighting one lights the other
# (bind_row_to_body / light_bodies / on_enemy_hovered).
#
# Split out of Overworld2 (docs/performance-backlog.md §1), the largest of the
# seams that file measures. The page still owns the two containers this fills
# (`_verify_box` and `_launch_row`, built in Overworld2._build_ui) and still
# decides when to rebuild; everything this needs of the run it reads through the
# page or asks GameLoop2 / GameState for directly, exactly as it did inline.
#
# `_page` is the Overworld2 that owns this checklist, typed loosely because
# Overworld2 names ReportChecklist and two class_names that name each other are a
# cyclic reference Godot resolves badly.
var _page: Node = null
var _box: Container = null           # the page's _verify_box (a ChecklistFlow)
var _launch: HBoxContainer = null    # the page's _launch_row

# The per-game tick state, PUBLIC because it is this class's whole output and the
# page publishes read-only views of it under the names the tests already use.
# The lists below must be cleared as one (reset_state).
var fulfil_checks: Array = []        # [{check: CheckBox, instance: int}]
# Statuses 2.0 (§13) on the report checklist. `status_goal_checks` are the
# player's own BUFF goals — extra rows that pay when ticked, plus the `demand` rows
# that BITE when they are not; `bonus_checks` are the OPTIONAL bonus objectives an
# enemy's `bonus` side hangs off it; `instead_checks` are the "or instead" rows a
# burned enemy grows, each a second way to clear that body. All three are read into
# beat_game's `claims` on report; the required clauses (enemy buffs, player
# clauses) need no boxes of their own because they are folded into the goal line.
# `status` here is an OBJECTIVE KEY, not a bare status id: a status held both for
# good and on loan has one row per instance (GameState.status_objectives), and the
# key is what tells the claim which of them was ticked. For the permanent bucket
# the key IS the bare id, so the name still reads true for the common case.
var status_goal_checks: Array = []   # [{check: CheckBox, status: String}]
var bonus_checks: Array = []         # [{check: CheckBox, instance: int, status: StringName}]
var trigger_checks: Array = []       # the same, for Poison's tick-any-time rows
var every_game_checks: Array = []    # the same, for Freeze's every-game rows
var instead_checks: Array = []       # [{check: CheckBox, instance: int, status: StringName}]
# Each carried weapon's goal row (_add_weapon_rows): [{check: CheckBox, key: String}].
var weapon_checks: Array = []
# A GROUP's row boxes (`_arm_launcher`), which answer nothing themselves: a tick
# asks which body on the board and presses that body's own (hidden) box, which is
# the one in the lists above. Kept apart so nothing reads a launcher as a claim;
# the test bot ticks through these, as a player does. [{check, group: [instance]}]
var goal_launchers: Array = []       # a group's goal row
var row_launchers: Array = []        # a group's way out, bonus, Poison and Freeze rows
# Bindings for the event-goal section, cleared with the rest in reset_state.
# Each entry is {check, index into GameState's array}.
var event_goal_checks: Array = []
var levelup_check: CheckBox = null   # null when the character has no level-up
# Mysterious Mask (§3.1): one level-up row per character worn, keyed by their id.
var mask_levelup_checks: Dictionary = {}
# The WINNING-RUN rows as the "Completed Game" confirm needs them:
# [{check: CheckBox, label: String, note: {read, write, placeholder}}], in the
# order they were built. The checklist already holds the same boxes in
# `status_goal_checks` and `levelup_check`; this is the one list that has them
# TOGETHER with the words and the note accessors that go with each, which is what
# the review block in front of the report is made of (winning_run_review).
var winning_rows: Array = []
# Checklist row -> board body (see bind_row_to_body). `row_paints` is instance ->
# the paint callables of every row written about that body; `lit_instances` is
# what is lit right now, from whichever end the mouse is on.
var row_paints: Dictionary = {}
var lit_instances: Dictionary = {}

# This half's repaint guard — the standing list's signature. See the
# "repaint guards" block in Overworld2, which explains all three of them.
var _sig: String = ""

# The REPORT step's own signature: what the tick-box list was built to say about
# the board. The standing list's guard above stops it repainting when nothing
# changed; this one does the opposite job — it is how the page notices that
# something DID, while a game is in play (see play_panel_stale).
var _play_sig: String = ""

func _init(page: Node, box: Container, launch: HBoxContainer) -> void:
	_page = page
	_box = box
	_launch = launch

# Build the self-report panel for the chosen game: a launch button (when the
# game can be launched) and a fulfilment checkbox per following enemy so old
# goals can be cleared this game (§2).
func populate_play_panel() -> void:
	# The report step and the standing checklist share _box, so taking it
	# over here has to drop the standing list's signature — otherwise the next
	# return to the offering would match a signature describing rows this panel
	# replaced, and leave the report step's checklist on screen. Not guarded
	# itself: it holds the player's TICKS, and rebuilding it is what the tick
	# handlers rely on.
	# NOTHING TO BUILD ON. This is reachable a frame late (_rebuild_soon), by which
	# time the page may have been torn down — a test that freed the overworld, a
	# run that ended — and the containers below belong to it.
	if _page == null or not is_instance_valid(_page) \
			or _box == null or not is_instance_valid(_box) \
			or _launch == null or not is_instance_valid(_launch):
		return
	# …or the run may simply have moved on to the next screen while the rebuild was
	# in the queue. Asked BEFORE the clears, not after: emptying the box and then
	# returning is how the standing checklist gets wiped by a game that is over.
	if _page._chosen.is_empty():
		return
	_sig = ""
	_play_sig = _play_panel_sig()
	_page._clear(_launch)
	_page._clear(_box)
	reset_state()
	_card_memo = {}
	var game: GameData = _page._chosen["game"]
	# "Open the real game" — launches the executable/shortcut in the game's
	# file_location column (falling back to its store page). Only games with a
	# launch target get the button.
	if game.has_launch_target():
		var play_btn := HoverButton.new()
		play_btn.text = "▶  Play %s" % game.display_name
		play_btn.custom_minimum_size = Vector2(0, 38)
		play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		play_btn.add_theme_stylebox_override("normal", UITheme.flat(Color(UITheme.GO_FILL, 0.9), 8, 8, 1, UITheme.GO_RIM))
		play_btn.add_theme_color_override("font_color", Color(0.6, 1.0, 0.8))
		play_btn.pressed.connect(func(): game.launch())
		_launch.add_child(play_btn)
	# NO ★ RATE BUTTON HERE ANY MORE. It sat under the Play button, which offered
	# the score while the game was still in front of the player — the one moment
	# they have not finished forming the opinion it is asking for. It lives on the
	# haul screen now (PostCombatScreen._rate_button), beside the cover of the game
	# that just ended, which is where there is finally something to say.

	# One clean checklist of everything to verify this game. Tick what you actually
	# did, then press "Completed Game" once (§2 / §3.1):
	#   • EVERY ENEMY on the board, in one list — the ones that walked on when you
	#     took this game and the ones that have been following you for ten;
	#   • the character LEVEL-UP challenge;
	#   • the event goals.
	#
	# THERE IS NO "GOAL" BOX. The enemy the card advertised used to get an
	# emphasised row of its own at the top, because it was the game's own enemy and
	# beating the game was what cleared it. Nothing is a game's own enemy any more
	# (GameLoop2.arrivals): a body that walked on this game and a body you have
	# owed since three games ago are the same kind of debt, and asking about them
	# in two different places said they were not.
	_box.add_child(_verify_head_row("Tick what you did:"))

	# On the Amulet, playing the game is the win — not any goal on this list (see
	# report()). Said at the top, because a checklist is otherwise exactly where a
	# player would look for the win condition and not find it.
	if bool(_page._chosen.get("amulet", false)):
		var win_note := Label.new()
		win_note.text = "🏆  Completing this game wins the run — everything below is a bonus."
		win_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		win_note.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
		win_note.add_theme_color_override("font_color", UITheme.GOLD)
		_box.add_child(win_note)

	# THE WINNING-RUN SECTION. The player's own standing rows (§13) and the
	# character's level-up sit under one header now, because they turned out to be
	# the same kind of promise: neither is answered by anything that happens inside
	# the hour you spend at the game, and both are claims about a run you took all
	# the way to a win. The header says the shared condition once and the rows nest
	# under it, exactly as an enemy's bonuses nest under the body they hang off.
	# `_verify_head`, not `_verify_head_row`: that one carries the "N done" button,
	# and one door into the record per panel is the whole of what it is for.
	#
	# ONLY WHEN THERE IS SOMETHING UNDER IT. This list is three headed sections now
	# (see the `_verify_head` calls below), and a header with no rows beneath it is
	# a section the player scans for and does not find — which is worse than one
	# fewer heading on the narrowest column on the page.
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	var winning: Array = GameState.status_objectives()
	if not _settled_at_the_end_is_empty(ch, winning):
		_box.add_child(_verify_head(WINNING_RUN_HEAD))

	# Challenges that pay out every game you satisfy them, and the `demand` rows
	# that CHARGE for every game you don't — so they are on the report step of
	# EVERY game rather than belonging to any one enemy. A demand is tinted like
	# the threat it is: on this list an unticked box usually means a prize forgone,
	# and on that one row it means a bill.
	for row in winning:
		var sd: StatusData = row["status"]
		var stacks: int = int(row["stacks"])
		# A BORROWED goal says so on the row itself, not only in its hover
		# (docs/potions-design.md §5.3): this is the line the player reads to decide
		# what to chase, and one that expires tonight is a different offer.
		var games: int = int(row.get("games", 0))
		# ONE ROW PER INSTANCE (§5.4): the stacks the run owns and every borrowed
		# application beside them, each with its own clock, its own tick and its own
		# payout. `key` is what holds two rows of the same status apart everywhere
		# downstream — the tick, the claim, the demand's bill.
		var key: String = String(row["key"])
		# THE LEDGER'S OWN WORDING, spelled out. The row leads with the status's
		# SYMBOL and a bare "×3" (_status_prefix), which reads because the art is
		# right beside it; the record is a line of text on another screen, so it
		# says which status in as many words.
		# A demand whose damage a held piece takes (Gecko Gi, docs/loot-passives.md
		# §17) says so on the row: "or take 3 Damage" over a bill that will not
		# land would be the list lying about what skipping it costs.
		var objective: String = sd.objective_text(StatusData.PLAYER, stacks)
		var ward: Dictionary = LootPassives.warding(sd.id) \
			if sd.is_demand(StatusData.PLAYER) else {}
		if not ward.is_empty():
			objective += " (%s: no damage)" % LootPassives.proxy(ward["def"]).display_name
		var srow := verify_row(
			"%s %s%s" % [_status_prefix(sd, stacks), objective,
				StatusData.clock_suffix(games)],
			_status_row_tint(sd), false, null, null, 0,
			_status_mark(sd, stacks, StatusData.PLAYER, false, games))
		_add_row(srow["row"], GameLoop2.row_answered("status:%s" % key), true)
		status_goal_checks.append({"check": srow["check"], "status": key})
		_arm_winning_row(srow["check"], "status:%s" % key)
		# The mark is described rather than handed over: the confirm's review is
		# built later and from a different frame, and a Control built here would
		# either be reparented out of this list or be a freed node by then. So the
		# row carries what it takes to build a SECOND one — see `_review_mark`.
		winning_rows.append({"check": srow["check"],
			"label": "%s ×%d — %s" % [sd.display_name, stacks, objective],
			"mark": {"status": sd, "stacks": stacks, "games": games},
			"note": _status_note_hooks(sd)})

	# Level-up challenge (§3.1): a per-game Yes/No for the character's condition,
	# with its reward shown inline so the payoff reads at a glance.
	#
	# IT IS A WINNING-RUN ROW TOO, which is why it moved under this header and why
	# its notes button went with the confirm that used to ask for one. A level-up is
	# not something the hour at the game settles either: the condition is met over a
	# run, and it is the run reaching a win that makes meeting it worth anything.
	if ch != null and ch.level_up_condition != "":
		var lu_text: String = "Leveled up — %s" % ch.level_up_condition
		if ch.level_up_reward != "" and ch.level_up_reward.to_upper() != "N/A":
			lu_text += "   → %s" % ch.level_up_reward
		var lu_row := verify_row(lu_text, UITheme.GOLD, false, null, ch)
		levelup_check = lu_row["check"]
		_add_row(lu_row["row"], GameLoop2.row_answered(LEVELUP_KEY), true)
		_arm_winning_row(lu_row["check"], LEVELUP_KEY)
		winning_rows.append({"check": lu_row["check"], "label": lu_text,
			"mark": {"character": ch}, "note": _level_up_note_hooks(ch)})
	# …AND ONE PER MASK (Mysterious Mask, §3.1). The same row, worded with whose
	# condition it is, because meeting it pays THAT character's reward and not the
	# hero's. Keyed apart so ticking one never answers the other.
	for mch in GameState.masked_character_data():
		var m_text: String = "Leveled up as %s — %s" % [mch.display_name, mch.level_up_condition]
		if mch.level_up_reward != "" and mch.level_up_reward.to_upper() != "N/A":
			m_text += "   → %s" % mch.level_up_reward
		var m_row := verify_row(m_text, UITheme.GOLD, false, null, mch)
		var m_key: String = mask_levelup_key(mch.id)
		mask_levelup_checks[mch.id] = m_row["check"]
		_add_row(m_row["row"], GameLoop2.row_answered(m_key), true)
		_arm_winning_row(m_row["check"], m_key)
		winning_rows.append({"check": m_row["check"], "label": m_text,
			"mark": {"character": mch}, "note": _level_up_note_hooks(mch)})

	# EVENT GOALS (docs/event-sheet-authoring.md §5), nested under the SAME header
	# as the rows above them: a BONUS that merely expires, answered at the same
	# moment as a status goal and a level-up, and that is what this section is: the
	# things the report settles, as against the bodies on the board below. (Curses
	# had rows here until 14 Nov 2026; a curse is a card in the pack now.)
	_add_event_goal_rows()

	# …AND THE BODIES WHOSE GOALS THE WIN SETTLES (§7.7). A `game beaten` body is
	# answered at the same moment as everything above it — its box arms, nothing
	# happens until the game is handed in, and the report is what cashes it — so
	# it belongs under this header and not under the bodies that resolve on the
	# spot. Grouping by WHEN a row settles is the whole job these two headers do.
	#
	# Its add-on rows come WITH it (see `_add_body_rows`): a clause tightens this
	# goal and a bonus hangs off this body, and either one left behind in the other
	# section would be a row naming nothing.
	_add_body_groups(_bodies_settled_at_the_end(), true)

	# GOAL FIRST, then whose it is. The checklist is scanned for "what did I
	# actually do", and the goal is the part being answered — the enemy's name is
	# the label on it. Leading with the name made every row start with a proper
	# noun the player has to read past to reach the thing they're ticking.
	#
	# EVERY body on the board, on the same terms and in board order. The ones that
	# walked on when this game was taken are simply the last ones in the list.
	#
	# UNDER A HEADER, AND NOT INDENTED UNDER IT. The two sections above are goals
	# that are settled when the run or the game is handed in; these are the bodies
	# standing on the board beside the list, and a tick here resolves on the spot.
	# The header is what says the list changed subject. The rows stay flush with it
	# rather than nesting, because they do not belong to it the way a bonus belongs
	# to the body above it — it is a label on a section, not a sentence they finish.
	if not _bodies_settled_now().is_empty() or not GameLoop2.cleared_this_game.is_empty() \
			or not WeaponSystem.carried().is_empty():
		_box.add_child(_verify_head(ANY_TIME_HEAD))
	# THE WEAPONS' GOALS (docs/loot-passives.md §12), first under the header: each
	# carried weapon's goal is +1 Charge, once per game, and resolves on the spot —
	# so a game that is then LOST keeps the charge.
	_add_weapon_rows()
	_add_body_groups(_bodies_settled_now())
	# A BODY YOU ALREADY KILLED THIS GAME still has a line on this list, and its
	# bonus is still claimable off it (§2.1). Without this the row for a cleared
	# enemy vanished on the next repaint and took the optional objective you had
	# earned with it — silently, and only for the players who ticked in the
	# "wrong" order.
	for inst in GameLoop2.cleared_this_game.keys():
		if GameLoop2.entry_for(int(inst)).is_empty():
			_add_ghost_rows(int(inst))
	# …and everything finished, under everything still to do.
	_flush_sunk()
	_card_memo = null

# ONE ROW PER CARRIED WEAPON: its goal, whose it is, and what ticking it pays.
# Keyed by the weapon's own uid (WeaponSystem.goal_key), so two Hero Swords are two
# rows, and the key is per game — answered_rows is cleared when the next one starts
# — which is what makes it once per game. A weapon that is already full still
# gets its row: the goal was done either way, and the row says the charge had
# nowhere to go rather than refusing to be ticked.
func _add_weapon_rows() -> void:
	for carried in WeaponSystem.carried():
		var entry: Dictionary = carried["entry"]
		var w: WeaponData = WeaponSystem.def(entry)
		var key: String = WeaponSystem.goal_key(entry)
		var text: String = "%s — %s   → +1 Charge (%d / %d)" % [w.goal, w.display_name,
			WeaponSystem.charges_of(entry), WeaponSystem.max_charges(entry)]
		var mark: Control = UITheme.crisp_tex(LootPassives.load_weapon_art(w), PORTRAIT_SIZE)
		var row := verify_row(text, WeaponSystem.WEAPON_COLOR, false, null, null, 0, mark)
		_add_row(row["row"], GameLoop2.row_answered(key))
		_arm_row(row["check"], key, "You completed %s's goal: %s." % [w.display_name, w.goal],
			func() -> void: _resolve_weapon_goal(entry, key), {},
			func() -> Control: return confirm_subject(LootPassives.load_weapon_art(w),
				w.display_name, w.goal))
		weapon_checks.append({"check": row["check"], "key": key})

func _resolve_weapon_goal(entry: Dictionary, key: String) -> void:
	var w: WeaponData = WeaponSystem.def(entry)
	GameLoop2.mark_row_answered(key)
	GameLoop2.record_completed_goal("weapon", "Charged: %s — %s" % [w.goal, w.display_name],
		String(w.id), "%s — %s" % [w.display_name, w.goal])
	var landed: int = WeaponSystem.goal_done(entry)
	if landed <= 0:
		_announce("%s is already full — the goal is logged." % w.display_name, UITheme.TEXT_DIM)
	elif WeaponSystem.is_ready(entry):
		_announce("%s is charged — Swing it from your pack!" % w.display_name, UITheme.SUCCESS)
	else:
		_announce("%s +1 Charge (%d / %d)." % [w.display_name,
			WeaponSystem.charges_of(entry), WeaponSystem.max_charges(entry)], UITheme.GOLD)

# THE WORDS ON A BODY'S GOAL ROW: the goal, and whose it is.
#
# NO "Cleared:" PREFIX. It used to lead every one of these, and it was a claim
# the row had not earned: an unticked row said "Cleared: Defeat 3 bugs", an
# ARMING row says it about something that will not resolve until the game is
# handed in, and a counter sitting at 1 of 3 said it about two bugs that are
# still alive. What the row is FOR is the goal; whether it is done is what the
# box, the green wash and the sink to the bottom of the list already say three
# times over. It also reads like the rows it now sits beside, which lead with
# their own sentence ("If the difficulty is increased …", "Leveled up — …").
#
# THE LEDGER KEEPS IT (`record_completed_goal` in `_resolve_goal_now`), because
# there it is true: that line is only written when the goal has actually been
# met, and a flat list of past sentences on another screen needs the word that
# says what happened. NOT `goal_text_for`,
# which joins the add-ons onto it as one run-on sentence — on this list each add-on
# is a row of its own beneath this one, coloured for the kind it is
# (_add_clause_rows / _add_instead_rows / _add_bonus_rows).
#
# The RECORD still takes the full sentence (`record_completed_goal` in
# _arm_goal_row): a line in the completed-goals log has no rows under it to carry
# the clauses, so dropping them there would be dropping half of what was done.
# --- which section a body's goal belongs in (§7.7) --------------------------
#
# The sheet's `Ticked` decides it, and the two lists are the two headers: a
# `game beaten` body is settled by the win, like a status goal and the level-up;
# everything else resolves the second it is confirmed.

# Whether this body's goal waits for the game to be beaten.
func _settles_at_the_end(entry: Dictionary) -> bool:
	var e: GoalEnemyData = entry.get("enemy")
	return e != null and e.settled_by_beating()

func _bodies_settled_at_the_end() -> Array:
	var out: Array = []
	for entry in GameLoop2.stack:
		if _settles_at_the_end(entry):
			out.append(entry)
	return out

func _bodies_settled_now() -> Array:
	var out: Array = []
	for entry in GameLoop2.stack:
		if not _settles_at_the_end(entry):
			out.append(entry)
	return out

# --- identical bodies share ONE row ----------------------------------------
#
# Four Floating Eyes used to be four identical rows — "Beat a game without using
# melee attacks — Floating Eye", four times — and on a real run that wall pushed
# everything under it (the weapon's goal, the Any-time header) off the bottom of
# the column. Worse, four boxes side by side invited four ticks for one deed.
#
# So bodies that are THE SAME PROBLEM are drawn once, with a ×N on the row: same
# enemy, same goal sentence, nothing riding them. And one tick is ONE body — the
# group's box always answers for exactly one of them, and the row comes back for
# the next. Beating "without melee" once clears one Eye; doing it again (another
# game, or twice in this one) is a second tick. That is still the honour system,
# but now the list's shape says one deed, one body.
#
# NOT GROUPED: a boss, and a counted goal (its tally is per body). Those keep a
# row each, as before.
#
# BODIES CARRYING STATUSES GROUP TOO, when they carry THE SAME ONES (the owner,
# 11 Dec 2026). They used to keep a row each, on the reasoning that a body's
# bonus, its way out and its buff strip are its own. True, and it cost the test
# bot's Batsaac run a 961-row checklist: 382 bodies, every one stunned and
# strengthened, three enemies between them, and the page took 0.8 s to rebuild it
# after every tick. Two bodies with the same statuses at the same stacks on the
# same clock have the same rows, word for word, so they are drawn once — and
# which body a tick is FOR is answered on the board instead: ticking a group's
# row opens the board pick (`_arm_launcher`), and the player clicks the one they
# did it to.
static func groupable(entry: Dictionary) -> bool:
	var e: GoalEnemyData = entry.get("enemy")
	return e != null and not e.is_boss() and not e.is_counted()

# Everything that makes one body's rows differ from another's, so two bodies with
# the same key draw the same rows word for word and tick for tick.
static func group_key(entry: Dictionary) -> String:
	var e: GoalEnemyData = entry.get("enemy")
	var inst: int = int(entry.get("instance", 0))
	# A rift body hits twice as hard as its twin (docs/rifts-design.md §6), so the
	# two are not "the same body twice" and never share a row.
	var parts: PackedStringArray = PackedStringArray([String(e.id) if e != null else "",
		GameLoop2.goal_text_for(entry), "rift" if GameLoop2.is_rift_body(entry) else "",
		GameLoop2.entry_name(entry)])
	# THE STATUSES, each at its stacks and on its clock — the buff strip, the
	# clauses, the ways out and the bonuses are all read off these…
	for row in GameLoop2.enemy_statuses(entry):
		var sid: StringName = (row["status"] as StatusData).id
		parts.append("%s:%d:%d" % [sid, int(row["stacks"]), int(row.get("games", 0))])
		# …and WHAT HAS BEEN TICKED AGAINST THIS BODY under each one. A body whose
		# bonus is armed shows that row ticked, so it is not the same rows as its
		# twin any more: the tick splits it off onto rows of its own, where the
		# player can see it and take it back.
		if GameLoop2.bonus_armed(inst, sid) \
				or GameLoop2.row_answered("bonus:%d:%s" % [inst, sid]):
			parts.append("b")
		if GameLoop2.is_triggered(entry, sid):
			parts.append("t")
		if GameLoop2.every_game_armed(inst, sid):
			parts.append("e")
	# The body's own goal, answered or armed, and a way out taken.
	if body_done(inst):
		parts.append("done")
	if GameLoop2.row_armed("goal:%d" % inst):
		parts.append("armed")
	if GameLoop2.row_answered("instead:%d" % inst):
		parts.append("instead")
	return "|".join(parts)

# `entries` in the same order, with identical groupable bodies folded into the
# first one's place: [[entry], [entry, entry, entry], …].
static func group_bodies(entries: Array) -> Array:
	var out: Array = []
	var at: Dictionary = {}
	for entry in entries:
		if not groupable(entry):
			out.append([entry])
			continue
		var key: String = group_key(entry)
		if at.has(key):
			(out[int(at[key])] as Array).append(entry)
		else:
			at[key] = out.size()
			out.append([entry])
	return out

# The body a group's box answers for: the first whose goal is still open this
# game, front line first — that is the one that hits next, so it is the one a
# player would clear first given the choice. -1 when every one of them is
# answered.
# Whether this body's goal is already settled THIS GAME. A body goal is not an
# `answered_rows` row — `fulfill` records the BODY (`body_finished_this_game`) —
# so asking `row_answered` alone would aim a group's box at a stunned survivor
# that was already ticked. The key still counts for a counted or armed goal.
static func body_done(inst: int) -> bool:
	return GameLoop2.body_finished_this_game(inst) \
		or GameLoop2.row_answered("goal:%d" % inst)

# Draw a list of bodies, grouped. `standing` picks the read-only rows of the
# list shown between games.
func _add_body_groups(entries: Array, at_the_end: bool = false, standing: bool = false) -> void:
	for group in group_bodies(entries):
		if (group as Array).size() == 1:
			if standing:
				_add_standing_body_row(group[0], at_the_end)
			else:
				_add_body_rows(group[0])
		elif standing:
			_add_standing_group_row(group, at_the_end)
		else:
			_add_group_row(group)

# THE ×N CHIP, on the row in place of N copies of it.
func _count_chip(n: int, done: int, color: Color) -> Control:
	var chip := UITheme.chip("×%d" % n if done <= 0 else "%d / %d" % [done, n],
		color, UITheme.FONT_LABEL)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.mouse_filter = Control.MOUSE_FILTER_PASS
	chip.tooltip_text = ("%d of these, same goal and statuses. Each tick is for one: "
		+ "tick it, then pick it on the board.") % n
	return chip

# All of a group's instances light with its row, and its row with any of them.
func _bind_group(row: Control, paint: Callable, group: Array) -> void:
	var all: Array = []
	for entry in group:
		var inst: int = int(entry.get("instance", 0))
		all.append(inst)
		var rows: Array = row_paints.get(inst, [])
		if not rows.has(paint):
			rows.append(paint)
		row_paints[inst] = rows
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	_bind_hover(row, func(): light_bodies(all), func(): light_bodies([]))

# ONE ROW FOR A GROUP ON THE REPORT STEP, WITH ONE BOX, AND THE BOARD SAYS WHICH
# (the owner, 11 Dec 2026). The row carried a box per body for a while, in board
# order, so hovering one showed which body it was for — workable at three, and a
# strip of 127 boxes on a run with 127 of them. Now there is one box, and ticking
# it opens the BOARD PICK the Old Beggar and Scare Monster use: the group's bodies
# light up on the board and the player clicks the one they did it to. One deed,
# one body, chosen where the bodies are.
#
# EACH BODY STILL HAS ITS OWN BOX, HIDDEN (`_group_boxes`), wired exactly as a
# lone body's row is — the confirm, the arming, the claim lists the report reads,
# the review's mirror. The row's box only asks which one and then presses that
# body's box for it, so a grouped tick and a lone tick are the same tick.
#
# THE SUB-ROWS ARE DRAWN ONCE TOO, under the group's goal: the clauses, the ways
# out, Poison's and Freeze's rows and the bonuses, each its own launcher. The
# bodies have the same statuses (`group_key`), so these are the same rows word
# for word; a tick on one picks the body the same way.
func _add_group_row(group: Array) -> void:
	var ordered: Array = _board_order(group)
	var first: Dictionary = ordered[0]
	var e: GoalEnemyData = first["enemy"]
	var at_the_end: bool = _settles_at_the_end(first)
	var tint: Color = UITheme.GOLD if at_the_end else UITheme.TEXT
	# The FIRST body's instance for the portrait and its buff strip (they are
	# everyone's: same enemy, same statuses), bound to none of them — the whole
	# group is bound below.
	var row := verify_row(_goal_row_text(first), tint, false, e, null,
		int(first["instance"]), _finish_mark() if at_the_end else null, {}, false)
	var line: HBoxContainer = (row["row"] as Control).get_child(0)
	var launcher: CheckBox = row["check"]
	launcher.name = "GroupLaunch"
	var chip: Control = _count_chip(group.size(), 0, tint)
	line.add_child(chip)
	line.move_child(chip, launcher.get_index())
	var frame: Control = row["row"]
	_bind_group(frame, row["paint"], group)
	_add_row(frame)
	var boxes: Array = _group_boxes(frame, ordered, func(cb: CheckBox, inst: int) -> void:
		fulfil_checks.append({"check": cb, "instance": inst})
		if at_the_end:
			_arm_goal_at_the_end(cb, inst, e)
		else:
			_arm_goal_row(cb, inst, e, true))
	if at_the_end:
		_round_box(launcher)
	_arm_launcher(launcher, boxes, "tick its goal" if at_the_end else "defeat",
		at_the_end, e)
	goal_launchers.append({"check": launcher, "group": boxes.map(func(p): return p[1])})
	_add_clause_rows(first, ordered)
	_add_instead_rows(first, ordered)
	_add_trigger_rows(first, ordered)
	_add_every_game_rows(first, false, ordered)
	_add_bonus_rows(first, false, ordered)

# The bodies in BOARD ORDER, front line first: the order a pick that cannot be
# made on the board (no board up) falls back to, since the front line hits next.
static func _board_order(group: Array) -> Array:
	var ordered: Array = group.duplicate()
	ordered.sort_custom(func(a, b):
		var ca: int = int(a.get("col", 0))
		var cb_: int = int(b.get("col", 0))
		return ca < cb_ if ca != cb_ else int(a.get("row", 0)) < int(b.get("row", 0)))
	return ordered

# ONE BOX PER BODY behind a group's row, each wired by `wire(cb, instance)`
# exactly as that body's own row would wire it. Returned as [[box, instance], …].
#
# NEVER ON SCREEN, AND NOT IN THE SCENE TREE AT ALL: a CheckBox costs ~0.17 ms to
# enter the tree (its theme, its notifications) and ~0.03 ms not to, and on the
# test bot's 382-body board that was 95 ms of every rebuild for 569 boxes nobody
# sees. They are held off the tree in one holder per row (the frame's
# `group_bodies` meta), which this checklist frees with the next rebuild
# (`_free_detached`) or when it goes itself.
var _detached: Array = []

func _group_boxes(frame: Control, ordered: Array, wire: Callable) -> Array:
	var holder := Control.new()
	holder.name = "GroupBodies"
	_detached.append(holder)
	frame.set_meta(&"group_bodies", holder)
	var out: Array = []
	for entry in ordered:
		var inst: int = int(entry["instance"])
		var cb := CheckBox.new()
		cb.name = "Body%d" % inst
		cb.set_meta(&"instance", inst)
		holder.add_child(cb)
		wire.call(cb, inst)
		out.append([cb, inst])
	return out

# THE GROUP ROW'S BOX: it answers nothing itself. It shows what its bodies' boxes
# show — they are identical, which is what put them in one group — and a tick asks
# WHICH body on the board, then presses that body's own box, which does what a
# lone body's tick does (a confirm for a goal or a way out, an arm for the rest).
#
# `arms`: the row arms and disarms rather than resolving, so the list is rebuilt
# straight after the press and the chosen body moves onto rows of its own (its
# tick is part of `group_key`). A resolving row rebuilds from its own Yes.
var _launch_revert: Callable = Callable()

func _arm_launcher(launcher: CheckBox, boxes: Array, verb: String, arms: bool,
		enemy: GoalEnemyData = null) -> void:
	var any_open: bool = false
	var all_on: bool = true
	for p in boxes:
		var cb: CheckBox = p[0]
		any_open = any_open or not cb.disabled
		all_on = all_on and cb.button_pressed
	if not any_open:
		_lock_row(launcher)
		return
	var quiet := {"on": false}
	var set_quietly := func(on: bool) -> void:
		if is_instance_valid(launcher):
			quiet["on"] = true
			launcher.button_pressed = on
			quiet["on"] = false
	if all_on:
		set_quietly.call(true)
	var who: String = enemy.display_name if enemy != null else "enemy"
	launcher.tooltip_text = ("%d of these, all alike. Tick it, then pick one on the "
		+ "board.") % boxes.size()
	launcher.toggled.connect(func(on: bool) -> void:
		if bool(quiet["on"]) or launcher.disabled:
			return
		var open: Array = []
		for p in boxes:
			var cb: CheckBox = p[0]
			if is_instance_valid(cb) and not cb.disabled and cb.button_pressed != on:
				open.append(p)
		if open.is_empty():
			set_quietly.call(not on)
			return
		# A pick still open on another group's row is put away first, and its box
		# put back: the page has room for one pick at a time.
		if _launch_revert.is_valid():
			var prior: Callable = _launch_revert
			_launch_revert = Callable()
			prior.call()
		var revert := func() -> void:
			_launch_revert = Callable()
			set_quietly.call(not on)
		var press := func(inst: int) -> void:
			revert.call()
			for p in open:
				if int(p[1]) == inst and is_instance_valid(p[0]):
					(p[0] as CheckBox).button_pressed = on
					break
			if arms:
				_rebuild_soon()
		var insts: Array = open.map(func(p): return int(p[1]))
		_launch_revert = revert
		var on_pick := func(chosen: Array) -> void:
			if not chosen.is_empty():
				press.call(int(chosen[0]))
		var cfg := {"candidates": insts, "count": 1, "exact": true,
			"verb": verb if on else "untick it", "noun": who, "nouns": who,
			"where": "on the board", "on_cancel": revert}
		var picking: bool = insts.size() > 1 and _page != null \
			and is_instance_valid(_page) and _page.has_method("begin_board_pick") \
			and _page.begin_board_pick(cfg, on_pick)
		# No board to pick on (or only one body left to pick): the front line's,
		# the one that hits next.
		if not picking:
			press.call(insts[0]))

# ONE BODY'S ROWS: its goal, then the add-ons hanging off it. Called from both
# sections, because which section it lands in is the only thing that differs.
func _add_body_rows(entry: Dictionary) -> void:
	var inst: int = int(entry["instance"])
	var e: GoalEnemyData = entry["enemy"]
	# THE TWO THINGS THE SHEET NOW SAYS ABOUT A GOAL (§7.7), and they are
	# independent: WHEN it can be answered (`Ticked`) and HOW MANY answers
	# finish it (`Count`).
	var at_the_end: bool = _settles_at_the_end(entry)
	var counted: bool = e != null and e.is_counted(int(entry.get("phase", 0)))
	# Tinted like the level-up row — the other thing on this list the hour at the
	# game does not settle — and leading with a FLAG, the way a status row leads
	# with its symbol and the level-up with the character's face. In a section
	# where every row is settled by the win, the flag is what says this one is a
	# body on the board rather than a standing challenge.
	var tint: Color = UITheme.GOLD if at_the_end else UITheme.TEXT
	var row := verify_row(_goal_row_text(entry), tint, false, e, null, inst,
		_finish_mark() if at_the_end else null,
		_goal_counter(entry) if counted else {})
	# NEVER SUNK, even when it has been ticked: a body still on the stack after
	# its goal was met is one with Health left over (effective_health > 1), and
	# it is still standing on the board beside this list.
	_add_row(row["row"])
	fulfil_checks.append({"check": row["check"], "instance": inst})
	# A COUNTED ROW IS ARMED BY ITS BUTTONS, not by its box (see `_goal_counter`),
	# so all there is to do here is lock one that has already finished — which
	# is the same thing `_arm_goal_row` and `_arm_goal_at_the_end` do first.
	#
	# COUNTED WINS OVER `game beaten` in the ARMING, and that is the right way
	# round rather than an oversight: `_count_up` still arms instead of resolving
	# on such a body (so the report is still what cashes it), and the row stays
	# OUT of the Completed Game review, because the review offers a box to tick
	# and a counter is not something you can answer from another screen. It is
	# still SECTIONED by `Ticked`, because the header is about when it settles and
	# that is true whichever control answers it. No goal on the roster is both.
	if counted:
		if GameLoop2.row_answered("goal:%d" % inst):
			_lock_row(row["check"])
	elif at_the_end:
		_arm_goal_at_the_end(row["check"], inst, e)
	else:
		_arm_goal_row(row["check"], inst, e)
	# The add-ons, each in the colour that says which kind it is: the required
	# clauses in red first (they tighten the row above), then the ways out and
	# the bonuses in gold. Order is the sentence's own — `goal_text_for` reads
	# "…and you must X or instead Y", and a list that put the way out above the
	# condition would be reading it backwards.
	_add_clause_rows(entry)
	_add_instead_rows(entry)
	_add_trigger_rows(entry)
	_add_every_game_rows(entry)
	_add_bonus_rows(entry)

# The pennant a `game beaten` body's row leads with, sized and boxed like the
# status symbol it sits beside so the section's rows line up down their left edge.
func _finish_mark() -> Control:
	var rect := TextureRect.new()
	rect.texture = UITheme.finish_flag(BADGE_SIZE, UITheme.GOLD)
	rect.custom_minimum_size = Vector2(BADGE_SIZE, BADGE_SIZE)
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rect.tooltip_text = "Settled when you complete the game."
	return rect

func _goal_row_text(entry: Dictionary) -> String:
	var who: String = GameLoop2.entry_name(entry)
	return "%s — %s" % [GameLoop2.entry_goal(entry), who if who != "" else "it"]

# The rows a body defeated MID-GAME leaves behind: its own, ticked and locked, and
# whatever bonus objectives it was carrying, still open.
func _add_ghost_rows(instance: int) -> void:
	var entry: Dictionary = GameLoop2.ghost_for(instance)
	if entry.is_empty():
		return
	var e: GoalEnemyData = entry.get("enemy")
	if e == null:
		return
	var row := verify_row(_goal_row_text(entry), UITheme.TEXT, false, e, null, 0)
	# A body that went down is a finished goal, so its row sinks with the other
	# finished ones — and its still-open bonus goes with it rather than being left
	# behind on its own, because a bonus with no body above it names nothing.
	_add_row(row["row"], true)
	_lock_row(row["check"])
	# Freeze's row stays open on a body beaten mid-game: ticking it now freezes
	# what is left of it (GameLoop2.arm_every_game).
	_add_every_game_rows(entry, true)
	_add_bonus_rows(entry, true)

# One enemy's goal row. Confirming it deals the goal's hit THERE AND THEN — the
# body dies if that is enough, and its loot lands on the square it fell in (§8.2)
# for you to go and pick up while the game is still on.
#
# `grouped` is a row standing for several identical bodies (_add_group_row): it
# always rebuilds after resolving, so the row comes back aimed at the next body —
# even when this one SURVIVED the hit, which leaves the list's shape unchanged
# and would otherwise leave the whole group locked behind one tick.
func _arm_goal_row(cb: CheckBox, instance: int, enemy: GoalEnemyData,
		grouped: bool = false) -> void:
	# A BODY THAT TOOK ITS HIT AND LIVED IS ANSWERED for this game, and stays
	# locked across a rebuild. `_arm_row` re-locks by `answered_rows`, which a body
	# goal is never written to (`fulfill` records the body instead), so without
	# this a stunned survivor's box came back open on the next repaint.
	if cb != null and body_done(instance):
		_lock_row(cb)
		return
	var name_of: String = enemy_name_of(instance)
	# Named rather than inline: GDScript cannot parse an argument after a
	# multi-line lambda (see `_arm_row`).
	var on_yes := func() -> void:
		_resolve_goal_now(instance, enemy)
		if grouped:
			_rebuild_soon()
	_arm_row(cb, "goal:%d" % instance,
		("You cleared ONE %s's goal — the others still need theirs." % name_of
			if grouped else "You cleared %s's goal." % name_of),
		on_yes, _enemy_note_hooks(enemy), _body_subject.bind(instance))

# WHAT ANSWERING A BODY'S GOAL ACTUALLY DOES. Split out of `_arm_goal_row`
# because it now has two ways in: a tick box, and the press of `+` that reaches a
# counted goal's target (§7.7). Both are the same event — the goal was met — and
# a second copy of this would be a second place for the bonus cash, the defeat
# bank or the rebuild to be forgotten.
func _resolve_goal_now(instance: int, enemy: GoalEnemyData) -> void:
	var name_of: String = enemy_name_of(instance)
	var standing: int = GameLoop2.stack.size()
	var at_game: GameData = _page._chosen.get("game")
	# Recorded from the entry as it stands, BEFORE the hit: `fulfill` can
	# take the body off the board, and the goal it was carrying goes with it.
	GameLoop2.record_completed_goal("enemy", "Cleared: %s — %s" % [
		GameLoop2.goal_text_for(GameLoop2.entry_for(instance)), name_of])
	GameLoop2.fulfill(instance, true)
	# THE BODY IS DONE, so whatever was armed against it pays now (§13). A
	# bonus row ticks to say "I did that" and waits here for the row that
	# says the enemy is finished with — which is this one. After `fulfill`,
	# so a body that died to the hit is a GHOST by the time the bonus asks,
	# and `claim_enemy_bonus` reads it off the ghost exactly as it always has.
	_cash_armed(instance)
	var gone: bool = GameLoop2.entry_for(instance).is_empty()
	# Banked here rather than at the report, because the report can no
	# longer see it: the body it would have looked up is already off the
	# board. Against the GAME it happened at and the CHARACTER who did it,
	# exactly as report() banks the ones it resolves itself.
	if gone and at_game != null and enemy != null:
		_page._record_defeat(at_game, enemy)
	_announce(
		("%s is down — its loot is on the board." % name_of if gone
			else "%s took the hit, and is stunned for %d turns." % [name_of, GameLoop2.GOAL_HIT_STUN]),
		UITheme.SUCCESS if gone else UITheme.GOLD)
	# The list itself changes shape when a body leaves it, so it is rebuilt
	# — safely, because every answered row is remembered by the loop, and
	# DEFERRED, because the box being locked by the caller is one of the
	# children the rebuild frees.
	if gone and standing > GameLoop2.stack.size():
		_rebuild_soon()

# A GOAL THE GAME BEING BEATEN IS WHAT SETTLES (§7.7) — the sheet's
# `Ticked: game beaten`.
#
# "Beat a game without using magic" cannot honestly be answered in the first five
# minutes, and until the goals sheet said so it was a box you could tick then:
# the row asked for a PROMISE where every other row on this list asks for a
# report. So these arm instead of resolving. They behave exactly like the status
# and level-up rows above them — on and off freely, nothing spent, and the report
# is what cashes them — and they are mirrored into the review inside the
# "Completed Game" confirm, which is the moment they are last askable.
#
# Their claim reaches the report through `ticked_fulfilments`, which has always
# handled an enemy box still open at the report and until now never saw one.
func _arm_goal_at_the_end(cb: CheckBox, instance: int, enemy: GoalEnemyData) -> void:
	var key: String = "goal:%d" % instance
	_arm_winning_row(cb, key)
	if cb != null and is_instance_valid(cb) and not cb.disabled:
		cb.tooltip_text = ("Settled by finishing the game. Tick it then, or on the "
			+ "Completed Game screen.")
	var name_of: String = enemy_name_of(instance)
	# INTO THE REVIEW with the status goals and the level-up: same list, same
	# mirror, same notes field. The label leads with the enemy's NAME because the
	# review is read away from the board, and the goal alone names nothing.
	#
	# …and with the body's own PORTRAIT, because EVERY row in that review leads
	# with the picture its checklist row leads with — a status's symbol, the
	# character's face, and now a body's portrait. That is the whole of what makes
	# the review read as a mirror rather than as a fresh set of questions, and
	# `test_the_review_rows_carry_the_pictures_their_checklist_rows_do` holds the
	# invariant. The `mark` carries the FACTS rather than a Control: the review is
	# built when the confirm opens, and a node moved out of this list would be
	# missing from the list behind the panel and freed with the panel.
	winning_rows.append({"check": cb,
		"label": "%s — %s" % [name_of, GameLoop2.entry_goal(
			GameLoop2.entry_for(instance))],
		"mark": {"enemy": enemy,
			"image": GameLoop2.entry_image(GameLoop2.entry_for(instance))},
		"note": _enemy_note_hooks(enemy)})

# === A COUNTED GOAL'S `+` (§7.7) ===========================================
#
# `Count: 3` on "Defeat 3 bugs" makes the row a tally instead of a tick box, and
# the press that reaches 3 is the one that does what the box would have done.
#
# WHY ONLY THE LAST PRESS CONFIRMS. Every irreversible row on this list is
# guarded by one "did you really?" (see `_arm_row`). A counted goal has exactly
# one irreversible moment — the press that resolves it — and the two before it
# spend nothing and can be taken straight back (`−`). Asking three times would
# train the player to click through the question that actually matters.

# The {at, target, locked, on_plus, on_minus} `verify_row` draws a counter from.
func _goal_counter(entry: Dictionary) -> Dictionary:
	var instance: int = int(entry.get("instance", 0))
	var enemy: GoalEnemyData = entry.get("enemy")
	return {
		"at": int(entry.get("progress", 0)),
		"target": enemy.count_target(int(entry.get("phase", 0))) if enemy != null else 1,
		"locked": GameLoop2.row_answered("goal:%d" % instance),
		"on_plus": func() -> void: _count_up(instance, enemy),
		"on_minus": func() -> void: _count_down(instance),
	}

func _count_up(instance: int, enemy: GoalEnemyData) -> void:
	var key: String = "goal:%d" % instance
	if GameLoop2.row_answered(key):
		return
	var target: int = GameLoop2.goal_target(instance)
	# NOT THE LAST PRESS: step the tally and repaint, and that is all. Nothing has
	# been spent, so there is nothing to ask about.
	if GameLoop2.goal_progress(instance) + 1 < target:
		GameLoop2.advance_goal(instance)
		_rebuild_if_behind()
		return
	var name_of: String = enemy_name_of(instance)
	var at_the_end: bool = enemy != null and enemy.settled_by_beating()
	var editor: TextEdit = null
	var note: Dictionary = _enemy_note_hooks(enemy)
	if not note.is_empty():
		editor = _note_editor(note)
	var on_confirm := func() -> void:
		# Re-asked rather than trusted: the confirm is a panel the player can sit
		# in, and a scroll or a bomb can finish this body while it is open.
		if GameLoop2.row_answered(key) or GameLoop2.entry_for(instance).is_empty():
			return
		if editor != null and is_instance_valid(editor) \
				and editor.text != String(editor.get_meta("was", "")):
			var write: Callable = note["write"]
			write.call(editor.text)
		GameLoop2.advance_goal(instance)
		# The row is done for this game either way; what differs is whether the
		# goal RESOLVES now or waits for the game to be handed in, exactly as it
		# does for a row that is a plain box (see `_arm_goal_at_the_end`).
		GameLoop2.mark_row_answered(key)
		if at_the_end:
			GameLoop2.arm_row(key)
			_announce("%s's goal is counted out — it settles when you complete "
				% name_of + "the game.", UITheme.GOLD)
			_rebuild_soon()
		else:
			_resolve_goal_now(instance, enemy)
			_rebuild_soon()
	ConfirmPanel.ask(_page, CONFIRM_TITLE, "",
		# NO `on_cancel`: a declined press was never banked in the first place
		# (`advance_goal` is inside the Yes), so there is nothing to put back —
		# unlike a tick box, which has to be un-pressed.
		"Yes, I did it", on_confirm, Callable(),
		_confirm_extra(_body_subject(instance), _note_block(editor)))

func _count_down(instance: int) -> void:
	if GameLoop2.row_answered("goal:%d" % instance):
		return
	if GameLoop2.retreat_goal(instance):
		_rebuild_if_behind()

# A TALLY STEP REBUILDS THE LIST ONLY IF THE PAGE HAS NOT (the test bot, 10 Dec
# 2026). `advance_goal` and `retreat_goal` say `loop_changed`, and the page's
# repaint rebuilds this list straight away when the tally it shows is behind
# (`play_panel_stale`: the signature carries every body's progress). The rebuild
# owed after it was a second one of the same list: with 100 bodies on the board,
# ~200 ms each (the bot's session BF filed a Skeletal Bastion's presses as 2.3 s
# frames; two presses: 1.7-1.9 s -> 1.5-1.6 s). Only the tally moves here, so a
# list the signature calls current is current. Anything else that rebuilds (a row
# answered, a goal armed) still rebuilds every time: the signature does not see
# those.
func _rebuild_if_behind() -> void:
	if _page != null and is_instance_valid(_page) and not _page._chosen.is_empty() \
			and not play_panel_stale():
		return
	_rebuild_soon()

# The (game, enemy) note the confirm writes, as the {read, write, placeholder}
# _arm_row wants — or {} when there is no pair to write about. The same accessors
# EnemyNoteModal uses, so a note taken at a tick and one written from the Atlas
# are the same note.
func _enemy_note_hooks(enemy: GoalEnemyData) -> Dictionary:
	var game: GameData = _page._chosen.get("game")
	if game == null or enemy == null:
		return {}
	return {
		"read": func(): return GameStats.enemy_note(game.id, enemy.id),
		"write": func(text): GameStats.set_enemy_note(game.id, enemy.id, text),
		"placeholder": "Build, route, what nearly killed you…",
	}

# The (game, character) LEVEL-UP note, as the {read, write, placeholder} block the
# review in front of the report wants. A standing condition reads completely
# differently game to game, which is why the note belongs to the pair rather than
# to the character.
#
# IT MOVED, RATHER THAN GOING. It used to be asked for by the level-up row's own
# confirm, and that row has no confirm any more — it arms and waits for the report
# like every other winning-run row, and an editor inside a box you can simply
# untick is a question with no moment attached to it. The moment is the report, so
# the editor is on the "Completed Game" confirm now (winning_run_review), which is
# also where the row is last askable. The same accessors EnemyNoteModal uses, so a
# note taken at the report and one written from the Collection are one note.
func _level_up_note_hooks(character: CharacterData) -> Dictionary:
	var game: GameData = _page._chosen.get("game")
	if game == null or character == null:
		return {}
	return {
		"read": func(): return GameStats.level_up_note(game.id, character.id),
		"write": func(text): GameStats.set_level_up_note(game.id, character.id, text),
		"placeholder": "What made the level-up possible here…",
	}

# The same, for the (game, STATUS) note behind a winning-run status goal. Paired
# the same way and for the same reason: "beat every boss without getting hit" is
# one condition and how you are getting on with it at Hades is not how you are
# getting on with it at Balatro.
func _status_note_hooks(status: StatusData) -> Dictionary:
	var game: GameData = _page._chosen.get("game")
	if game == null or status == null:
		return {}
	return {
		"read": func(): return GameStats.status_goal_note(game.id, status.id),
		"write": func(text): GameStats.set_status_goal_note(game.id, status.id, text),
		"placeholder": "How this one is going here…",
	}

# The event-goal section of the checklist. It counts down in games, and shows how
# long is left — an objective with a clock on it is a different
# decision on its last game than on its first, and the player cannot see the
# clock anywhere else.
func _add_event_goal_rows() -> void:
	# NO HEADER OF ITS OWN. These rows nest under WINNING_RUN_HEAD with the status
	# goals and the level-up — see the block in populate_play_panel that raises it.
	for i in range(GameState.event_goals.size()):
		var goal: Dictionary = GameState.event_goals[i]
		var left: int = int(goal.get("games_left", 0))
		var text: String = "Event goal — %s   → %s   (%d %s left)" % [
			goal.get("condition", ""), goal.get("effects_text", ""),
			left, "game" if left == 1 else "games"]
		var row := verify_row(text, UITheme.ACCENT, false)
		_add_row(row["row"], false, true)
		event_goal_checks.append({"check": row["check"], "index": i})
		# ARMED, NOT CLAIMED (see the winning-run block). This row used to confirm
		# and pay out on the spot, which made it the odd one out among the goals that
		# are not about a body on the board: a box you cannot untick, asked about
		# halfway through a game you have not finished. It behaves like a status goal
		# now — on and off as many times as you like, cashed by the report
		# (resolve_event_goals, which was already the path for anything left ticked).
		_arm_winning_row(row["check"], "event:%d:%s" % [i, goal.get("condition", "")])

	# The ones already CLAIMED this game, ticked and locked and on their way to the
	# bottom (§2.1). They are off the run — GameState.claim_event_goal took them —
	# so they are drawn from the loop's record of what they said rather than from a
	# live goal, and there is nothing to arm: a claim resolves once.
	for claimed in GameLoop2.claimed_event_goals:
		if not (claimed is Dictionary):
			continue
		var done_row := verify_row("Event goal — %s   → %s   (claimed)" % [
			(claimed as Dictionary).get("condition", ""),
			(claimed as Dictionary).get("effects_text", "")],
			UITheme.ACCENT, false)
		_add_row(done_row["row"], true, true)
		_lock_row(done_row["check"])

# Pay out whatever the player ticked in that section. Claims are resolved
# HIGHEST INDEX FIRST because claiming an event goal removes it from the array,
# and a low-index removal would shift every index recorded after it.
func resolve_event_goals() -> void:
	var claimed: Array = []
	for entry in event_goal_checks:
		# Skipping the ones already claimed mid-game (§2.1) — and skipping them
		# MATTERS here rather than merely being tidy: claiming an event goal removes
		# it from GameState's list, so the index this row recorded now points at a
		# different goal entirely.
		if _open_claim(entry.get("check")):
			claimed.append(int(entry.get("index", -1)))
	claimed.sort()
	claimed.reverse()
	for idx in claimed:
		var goal: Dictionary = GameState.claim_event_goal(idx)
		if goal.is_empty():
			continue
		# Into the run's ledger, exactly as a claim made mid-game is (§2.1) — the
		# report is simply the last moment a row can resolve, not a different kind
		# of resolution.
		# Into the run's ledger only — event goals are not on a game's lifetime
		# record (GameStats.GOAL_KINDS says why).
		GameLoop2.record_completed_goal("event",
			"Event goal — %s" % goal.get("condition", ""))
		var src: EventData2 = Data.get_event2(StringName(goal.get("event", &"")))
		var line: String = src.goal_met if src != null and src.goal_met != "" else \
			"Event goal met — %s." % goal.get("effects_text", "")
		Notifications.notify(line, UITheme.ACCENT)
		GameLog.add(line, UITheme.ACCENT)



# Every `demand` the report left unanswered, and what it cost (§13). Says what the
# hit was for AND what stopped it: a burn the tries absorbed whole took no Health,
# and a line that only quoted the 3 would read as a lie next to an unmoved bar.
func announce_status_penalties(res: Dictionary) -> void:
	for raw in res.get("status_penalties", []):
		if not (raw is Dictionary):
			continue
		var bite: Dictionary = raw
		var sd: StatusData = Data.get_status(StringName(bite.get("status", &"")))
		if sd == null:
			continue
		var ward: String = String(bite.get("warded_by", ""))
		if ward != "":
			var safe: String = "%s bites — %s takes it, no damage." % [sd.display_name, ward]
			Notifications.notify(safe, UITheme.TEXT_DIM)
			GameLog.add(safe, UITheme.TEXT_DIM)
			continue
		var dealt: int = int(bite.get("damage", 0))
		var blocked: int = int(bite.get("blocked", 0))
		var line: String = "%s bites — %d damage" % [sd.display_name, dealt]
		if blocked > 0:
			line += ", %d absorbed by the tries" % blocked
		line += "."
		Notifications.notify(line, UITheme.DANGER)
		GameLog.add(line, UITheme.DANGER)

# The OPTIONAL bonus rows an enemy's `bonus` sides hang off it (§13) — "and if you get 3
# achievements, gain +3 Small Chests". A row of its own rather than part of the
# goal line, because claiming it is a separate decision from meeting the goal: an
# enemy you failed can still pay its bonus, and one you beat need not have.
# The "or instead" rows a burned enemy grows (§13) — the SECOND WAY to clear this
# body, ticked when the player did the alternative rather than the goal.
#
# A row of its own and not a second reading of the goal row, because the two answer
# different questions and the run records them differently: ticking the goal says
# the enemy's condition was met, and this one says it never was. So this row
# deliberately carries NO Notes button — `verify_row` only grows one when it is
# handed the enemy — since a note here would be a note about how you beat a goal you
# didn't do. Same reason `ticked_status_claims` keeps these out of the fulfilments
# the report records defeats from.
# `group` (board order) draws the rows ONCE for a group of alike bodies, each
# with a launcher that asks which body (`_arm_launcher`); empty, for one body. The
# four builders below take the same argument and mean the same by it.
func _add_instead_rows(entry: Dictionary, group: Array = []) -> void:
	if entry.is_empty():
		return
	var instance: int = int(entry.get("instance", 0))
	var any_time: bool = GameLoop2.answered_any_time(entry)
	var grouped: bool = not group.is_empty()
	for row in GameLoop2.alternatives_for(entry):
		var sd: StatusData = row["status"]
		var stacks: int = int(row["stacks"])
		var games: int = int(row.get("games", 0))
		var irow := verify_row("%s or instead: %s%s" % [
			_status_prefix(sd, stacks), sd.alternative_text(StatusData.ENEMY, stacks, any_time),
			StatusData.clock_suffix(games)],
			UITheme.GOLD.lerp(UITheme.TEXT, 0.3), false, null, null, instance,
			_status_mark(sd, stacks, StatusData.ENEMY, false, games, any_time), {},
			not grouped)
		_add_row(irow["row"], false, true)
		var wire := func(cb: CheckBox, inst: int) -> void:
			instead_checks.append({"check": cb, "instance": inst, "status": sd.id})
			_arm_instead_row(cb, inst, sd, stacks, any_time, grouped)
		if grouped:
			_launch_rows(irow, group, wire, "clear the other way", false)
		else:
			wire.call(irow["check"], instance)
	# A BOSS CARRYING ONE SAYS SO (§7.1). The way out is void on a boss — its goal
	# is the only thing that takes it off the board — and until now that was said
	# by drawing nothing at all, which is indistinguishable from the burn having
	# failed to apply. A row with no tick box on it, in the dimmed colour the rest
	# of the read-only lines use.
	for row in GameLoop2.nullified_alternatives_for(entry):
		_add_row(_nullified_row(row), false, true)

# One way out's box. CLEARS THE BODY, so it resolves like the goal row it stands
# in for — the hit, the drop, the lot. Keyed on the INSTANCE and not on the
# status: clearing a body is clearing a body, so a second `instead` on the same
# one has nothing left to do and locks with it. `grouped`: the box is a group's
# (see `_arm_goal_row`), and the list is rebuilt after it whatever happened.
func _arm_instead_row(cb: CheckBox, instance: int, sd: StatusData, stacks: int,
		any_time: bool, grouped: bool = false) -> void:
	var alt_name: String = enemy_name_of(instance)
	# Named rather than inline: GDScript cannot parse an argument after a
	# multi-line lambda, and the confirm's subject follows it (see `_arm_row`).
	var on_yes := func() -> void:
			var standing: int = GameLoop2.stack.size()
			GameLoop2.record_completed_goal("enemy", "Cleared the other way: %s — %s" % [
				sd.alternative_text(StatusData.ENEMY, stacks, any_time), alt_name])
			GameLoop2.fulfill_instead(instance, sd.id)
			GameLoop2.mark_row_answered("instead:%d" % instance)
			# CLEARING IT THE OTHER WAY IS STILL CLEARING IT, so the bonuses armed
			# against this body cash here exactly as they do off its goal row.
			_cash_armed(instance)
			var gone: bool = GameLoop2.entry_for(instance).is_empty()
			_announce(
				("%s is down the other way — its loot is on the board." % alt_name
					if gone else "%s took the hit, and is stunned for %d turns." % [alt_name, GameLoop2.GOAL_HIT_STUN]),
				UITheme.SUCCESS if gone else UITheme.GOLD)
			if grouped or (gone and standing > GameLoop2.stack.size()):
				_rebuild_soon()
	var subject := func() -> Control:
		return confirm_subject(GameLoop2.entry_image(GameLoop2.entry_for(instance)), alt_name,
			sd.alternative_text(StatusData.ENEMY, stacks, any_time))
	_arm_row(cb, "instead:%d" % instance,
		"You cleared %s the other way." % alt_name, on_yes, {}, subject)

# A GROUP'S SUB-ROW: bound to every body, a hidden box per body wired by `wire`,
# and its own box turned into the launcher that asks which. `arms` as for
# `_arm_launcher`.
func _launch_rows(xrow: Dictionary, group: Array, wire: Callable, verb: String,
		arms: bool) -> void:
	var frame: Control = xrow["row"]
	_bind_group(frame, xrow["paint"], group)
	var boxes: Array = _group_boxes(frame, group, wire)
	var launcher: CheckBox = xrow["check"]
	launcher.name = "GroupLaunch"
	_arm_launcher(launcher, boxes, verb, arms, (group[0] as Dictionary).get("enemy"))
	row_launchers.append({"check": launcher, "group": boxes.map(func(p): return p[1])})

# THE REQUIRED CLAUSES, IN RED, UNDER THE GOAL THEY TIGHTEN (§13).
#
# A status on the body — or on the PLAYER, which taxes every body's goal — adds a
# condition: "and you must get 3 achievements". `goal_text_for` joins those onto
# the goal with "and" as one run-on sentence, and this list used to print that
# sentence whole in the row's own colour. Two things were wrong with it:
#
#   * THE HALF THAT HURTS WAS NOT MARKED. The one question the player asks of a
#     goal line is which part of it a buff put there, and a clause set in the same
#     grey as the goal it hangs off answers that only by being read carefully.
#   * IT WAS SAID TWICE. `goal_text_for` also carries the `instead` add-ons, and
#     `_add_instead_rows` has drawn those as rows of their own for as long as it
#     has existed — so an enemy with a way out had it in the sentence AND under it.
#
# So the goal row now carries the goal (`entry_goal`) and nothing else, and each
# add-on is a row beneath it in the colour that says which kind it is: red here,
# gold for the ways out and the bonuses. That is the same split the game-choice
# modal and the enemy card already draw with `UITheme.addon_row`, in this list's
# own row furniture.
#
# READ-ONLY, with no tick box. A clause is not something you claim — it is part of
# what has to be true before the goal row above it can be ticked — and a box that
# could be ticked and did nothing would say the opposite.
func _add_clause_rows(entry: Dictionary, group: Array = []) -> void:
	if entry.is_empty():
		return
	# A group's clause names every body in it, so it lights them all.
	var instance: int = int(entry.get("instance", 0)) if group.is_empty() else 0
	var any_time: bool = GameLoop2.answered_any_time(entry)
	for addon in GameLoop2.goal_addons_for(entry):
		if String(addon.get("kind", "")) != "clause":
			continue
		var sd: StatusData = addon.get("status")
		var stacks: int = int(addon.get("stacks", 0))
		var games: int = int(addon.get("games", 0))
		# WHOSE STATUS IT IS decides which side the chip's hover quotes: a clause can
		# come from the body (`enemy`) or from the PLAYER, whose own statuses tax
		# every body's goal at once, and the two sides of a status say different
		# things. `goal_addons_for` already carries the answer.
		var which: StringName = StatusData.PLAYER \
			if String(addon.get("source", "enemy")) == "player" else StatusData.ENEMY
		# The joiner leads, exactly as it does in `UITheme.addon_row` and for the
		# same reason: "and you must …" says how this row relates to the one above
		# it, where a row opening on the condition reads as a second goal.
		var crow: Control = _objective_row("%s %s" % [String(addon.get("joiner", "and")),
			String(addon.get("text", ""))],
			UITheme.addon_color(true), null, instance,
			_status_mark(sd, stacks, which, false, games, any_time))
		if not group.is_empty():
			_bind_group(crow, crow.get_meta(&"paint"), group)
		_add_row(crow, false, true)

# A TRIGGER ROW (Poison, the owner, 22 Nov 2026) is ticked ANY TIME, the body
# still standing, and takes effect AT ONCE: it switches the status's combat side
# on for that body ("it deals X less damage"). Unticking switches it off again —
# it has handed nothing over, so it is free to take back, like an armed bonus.
func _add_trigger_rows(entry: Dictionary, group: Array = []) -> void:
	if entry.is_empty():
		return
	var instance: int = int(entry.get("instance", 0))
	var any_time: bool = GameLoop2.answered_any_time(entry)
	var grouped: bool = not group.is_empty()
	for row in GameLoop2.trigger_objectives_for(entry):
		var sd: StatusData = row["status"]
		var stacks: int = int(row["stacks"])
		var games: int = int(row.get("games", 0))
		var trow := verify_row(
			"%s %s%s" % [_status_prefix(sd, stacks),
				sd.objective_text(StatusData.ENEMY, stacks, any_time),
				StatusData.clock_suffix(games)],
			UITheme.GOLD.lerp(UITheme.TEXT, 0.3), false, null, null, instance,
			_status_mark(sd, stacks, StatusData.ENEMY, false, games, any_time), {},
			not grouped)
		_add_row(trow["row"], false, true)
		if trow["check"] == null:
			continue
		var wire := func(cb: CheckBox, inst: int) -> void:
			trigger_checks.append({"check": cb, "instance": inst, "status": sd.id})
			if GameLoop2.is_triggered(GameLoop2.entry_for(inst), sd.id):
				cb.set_pressed_no_signal(true)
			cb.toggled.connect(func(on: bool) -> void:
				if cb.disabled:
					return
				if GameLoop2.set_triggered(inst, sd.id, on) and on:
					_announce("%s on %s: it deals %d less damage." % [sd.display_name,
						enemy_name_of(inst), stacks], UITheme.GOLD))
		if grouped:
			_launch_rows(trow, group, wire, "trigger %s on" % sd.display_name, true)
		else:
			wire.call(trow["check"], instance)

# FREEZE'S EVERY-GAME ROW (the owner, 29 Nov 2026): "Tick if you didn't freeze or
# lock anything this game: it gains 1 Stun, and if it is beaten, it freezes".
# Offered every game the body stands. It ARMS like a bonus — on and off freely,
# no confirm — and the report pays the Stun (GameLoop2._pay_every_game_rows).
# While it is ticked, beating the body's goal freezes it where it stood; ticked
# after the body was beaten, it freezes it then; unticked, a body it froze this
# game thaws.
func _add_every_game_rows(entry: Dictionary, sunk: bool = false, group: Array = []) -> void:
	if entry.is_empty():
		return
	var instance: int = int(entry.get("instance", 0))
	var any_time: bool = GameLoop2.answered_any_time(entry)
	var grouped: bool = not group.is_empty()
	for row in GameLoop2.every_game_objectives_for(entry):
		var sd: StatusData = row["status"]
		var stacks: int = int(row["stacks"])
		var games: int = int(row.get("games", 0))
		var erow := verify_row(
			"%s %s%s" % [_status_prefix(sd, stacks),
				sd.objective_text(StatusData.ENEMY, stacks, any_time),
				StatusData.clock_suffix(games)],
			UITheme.GOLD.lerp(UITheme.TEXT, 0.3), false, null, null, instance,
			_status_mark(sd, stacks, StatusData.ENEMY, false, games, any_time), {},
			not grouped)
		_add_row(erow["row"], sunk, true)
		if erow["check"] == null:
			continue
		var wire := func(cb: CheckBox, inst: int) -> void:
			every_game_checks.append({"check": cb, "instance": inst, "status": sd.id})
			if GameLoop2.every_game_armed(inst, sd.id):
				cb.set_pressed_no_signal(true)
			cb.toggled.connect(func(on: bool) -> void:
				if cb.disabled:
					return
				if not on:
					GameLoop2.disarm_every_game(inst, sd.id)
					return
				GameLoop2.arm_every_game(inst, sd.id)
				if GameLoop2.frozen_this_game.has(inst):
					_announce("%s is frozen where it stood." % enemy_name_of(inst),
						UITheme.ACCENT)
				else:
					_announce("%s is ticked — it pays when you complete the game." % [
						sd.display_name], UITheme.TEXT_DIM))
		if grouped:
			_launch_rows(erow, group, wire, "tick its %s row" % sd.display_name, true)
		else:
			wire.call(erow["check"], instance)

func _add_bonus_rows(entry: Dictionary, sunk: bool = false, group: Array = []) -> void:
	if entry.is_empty():
		return
	var instance: int = int(entry.get("instance", 0))
	var any_time: bool = GameLoop2.answered_any_time(entry)
	var grouped: bool = not group.is_empty()
	for row in GameLoop2.bonus_objectives_for(entry):
		var sd: StatusData = row["status"]
		var stacks: int = int(row["stacks"])
		var games: int = int(row.get("games", 0))
		var brow := verify_row(
			"%s %s%s" % [_status_prefix(sd, stacks),
				sd.objective_text(StatusData.ENEMY, stacks, any_time),
				StatusData.clock_suffix(games)],
			UITheme.GOLD.lerp(UITheme.TEXT, 0.3), false, null, null, instance,
			_status_mark(sd, stacks, StatusData.ENEMY, false, games, any_time), {},
			not grouped)
		_add_row(brow["row"], sunk, true)
		var wire := func(cb: CheckBox, inst: int) -> void:
			bonus_checks.append({"check": cb, "instance": inst, "status": sd.id})
			_arm_bonus_row(cb, inst, sd)
		if grouped:
			_launch_rows(brow, group, wire, "tick its %s bonus" % sd.display_name, true)
		else:
			wire.call(brow["check"], instance)

# A BONUS ROW ARMS; IT DOES NOT PAY. Ticking it says "I did that" and nothing
# happens yet; the reward lands when the ENEMY the bonus hangs off is cleared,
# because that is the row that says the body is finished with (GameLoop2.arm_bonus
# / claim_armed_bonuses).
#
# THERE IS NO CONFIRM ON IT, and that is the point of arming rather than claiming.
# `_arm_row`'s "did you really?" is the safeguard on a row that RESOLVES the moment
# you answer — an enemy that cannot be un-killed, a reward that cannot be handed
# back. An armed bonus has done none of that: unticking it disarms it, at no cost,
# so a question in front of it would be asking the player to confirm something they
# can simply undo. The confirm comes back when the enemy's own row is ticked, which
# is where the irreversible thing actually happens.
#
# ALREADY-CLEARED BODIES PAY ON THE SPOT. A bonus on a ghost (§2.1) has no enemy row
# left to wait for — that row was ticked, and this one is being caught up.
# The stack count is deliberately NOT a parameter: what the row PAYS is read at
# claim time (claim_armed_bonuses), because a stack can be shed between the tick
# and the cash, and the sentence should quote what was actually bought.
func _arm_bonus_row(cb: CheckBox, instance: int, sd: StatusData) -> void:
	if cb == null:
		return
	var key: String = "bonus:%d:%s" % [instance, sd.id]
	if GameLoop2.row_answered(key):
		_lock_row(cb)
		return
	if GameLoop2.bonus_armed(instance, sd.id):
		# Ticked on an earlier repaint and still waiting. Shown as ticked without
		# firing `toggled`, so a rebuild does not re-arm what is already armed.
		cb.set_pressed_no_signal(true)
	cb.toggled.connect(func(on: bool) -> void:
		if cb.disabled:
			return
		if not on:
			GameLoop2.disarm_bonus(instance, sd.id)
			return
		GameLoop2.arm_bonus(instance, sd.id)
		# The body is already done, so there is nothing left to wait for — a bonus
		# ticked against a ghost (§2.1) is catching up rather than waiting.
		if GameLoop2.body_finished_this_game(instance):
			_cash_armed(instance)
			return
		_announce("%s is ticked — it pays when %s is cleared." % [
			sd.display_name, enemy_name_of(instance)], UITheme.TEXT_DIM))

# Cash everything armed against `instance` and say what it bought. Called from the
# two rows that finish a body — its goal, and the `instead` that clears it the
# other way — and from a bonus ticked against a body that is already down.
func _cash_armed(instance: int) -> void:
	var body: Dictionary = GameLoop2.entry_for(instance)
	if body.is_empty():
		body = GameLoop2.ghost_for(instance)
	var any_time: bool = GameLoop2.answered_any_time(body)
	for row in GameLoop2.claim_armed_bonuses(instance):
		var sid := StringName(row.get("status", &""))
		var sd: StatusData = Data.get_status(sid)
		if sd == null:
			continue
		GameLoop2.mark_row_answered("bonus:%d:%s" % [instance, sid])
		var bonus_text: String = sd.objective_text(StatusData.ENEMY,
			int(row.get("stacks", 1)), any_time)
		GameLoop2.record_completed_goal("bonus", "Bonus: %s — %s" % [
			bonus_text, enemy_name_of(instance)], String(sid),
			"%s — %s" % [sd.display_name, bonus_text])
		_announce("%s paid out." % sd.display_name, UITheme.GOLD)

# What colour a player-side status row reads in. GOLD is the checklist's colour
# for "something you can earn"; a `demand` is the one row where leaving the box
# empty COSTS something, so it takes the danger tint.
func _status_row_tint(status: StatusData) -> Color:
	return UITheme.DANGER if status.is_demand(StatusData.PLAYER) else UITheme.GOLD

# How a status announces itself on a checklist row: its SYMBOL — the same art the
# board draws as a pip — and the stack count. "×3 —" carries the X the rest of the
# line was written against, which is the number the player has to hold in their
# head while they play; the art carries which status is asking, in the one form
# the player is already reading it in everywhere else (the hero strip, an enemy's
# pips, its card). The name is what the symbol is FOR, so spelling it out beside
# the icon is the row saying the same thing twice, on a list that has to stay
# glanceable.
#
# The name comes back when a status has no art (`_status_mark` returns no icon):
# an unlabelled row for a status with nothing to show would be a row that never
# says what it is.
#
# THE COUNT RIDES THE ICON now (the owner, 22 Nov 2026: "put the number next to
# the icon instead of a x2 to the side"): `_status_mark` draws it inside the chip,
# beside the picture, as the board's pips do, so a row with art opens on its
# sentence. The row builders trim the space this leaves.
func _status_prefix(status: StatusData, stacks: int) -> String:
	if status.image != null:
		return ""
	return "%s %d —" % [status.display_name, stacks]

const STATUS_ICON_SIZE := 22

# The symbol itself, as a row-leading chip — or null for a status with no art, in
# which case `_status_prefix` has already fallen back to the name. Carries the
# status's OWN hover card (the one the board's pips use), so the icon is not a
# symbol the player has to have memorised: it answers what it is, at what stack,
# and what that side does, in the same words the pip would.
func _status_mark(status: StatusData, stacks: int, which: StringName,
		nullified: bool = false, games: int = 0, any_time: bool = false) -> Control:
	if status == null or status.image == null:
		return null
	var frame := PanelContainer.new()
	var tint: Color = _status_row_tint(status) if which == StatusData.PLAYER else UITheme.GOLD
	frame.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.BG, 4, 2, 1, tint.lerp(UITheme.BORDER, 0.35)))
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Marked, like the character's, so "how many BODIES are on
	# this list" stays answerable — a status is not a body on the board, and a
	# boss that hands out Burn put its pip on the list beside its own portrait
	# (test_overworld2's _texture_rects_under counted it as a second body).
	frame.set_meta(&"status_portrait", true)
	# Timed rows carry the clock, like the board's pips do — the row's text says how
	# many games are left (clock_suffix) and the badge is what makes it findable
	# without reading the sentence.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(row)
	row.add_child(UITheme.timed_art(Cosmetics.status_art(status), STATUS_ICON_SIZE, games > 0))
	# The stacks, beside the picture (see `_status_prefix`).
	var count := Label.new()
	count.name = "StackCount"
	count.text = str(stacks)
	count.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	count.add_theme_color_override("font_color", tint)
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(count)
	HoverCard.attach(frame, _status_card(status, which, stacks, nullified, games, any_time))
	return frame

# Every per-game checklist binding, dropped together. The lists that
# must be cleared as one — a stale CheckBox left in any of them is a claim read
# off a freed node on the next report.
# --- a tick is a confirm, and a confirm resolves NOW (§2.1) ------------------
#
# The report used to be the only moment anything on this list could happen. That
# was fine while a game was one long wait for a single point; it is wrong now that
# the board moves whenever you fail and a kill is something you can go and make.
# So every box here asks once — "did you really?" — and on Yes the row RESOLVES on
# the spot: the enemy takes its hit and drops its loot on the board (§8.2), the
# reward is paid, the level is taken. Mid-game, while you are still playing.
#
# THERE ARE NO TAKE-BACKS. The confirm is the safeguard, and once past it the row
# locks: an enemy that is already dead cannot be un-killed, and a reward already
# in the pack cannot be handed back. (The Undo beside the lost-run tracker is a
# different thing — it takes back a TURN, which is the board's, not yours.)
#
# What a row has been answered for is remembered by GameLoop2, not by these
# boxes: the page rebuilds this list on every repaint, and a tick you cannot take
# back must not be something a repaint can lose.

# Swap one CheckBox's four icons for the ROUND pair, so an arming row is told
# apart from a resolving one by shape as well as by which header it is under.
# Both disabled icons go too: a locked armed row is still an armed row, and a
# square lock under a round box would read as a different row entirely.
func _round_box(cb: CheckBox) -> void:
	if cb == null or not is_instance_valid(cb):
		return
	cb.add_theme_icon_override("unchecked", UITheme.check_icon(false, false, true))
	cb.add_theme_icon_override("checked", UITheme.check_icon(true, false, true))
	cb.add_theme_icon_override("unchecked_disabled",
		UITheme.check_icon(false, true, true))
	cb.add_theme_icon_override("checked_disabled",
		UITheme.check_icon(true, true, true))

# Lock a row that has been answered — visibly done rather than merely disabled,
# because a greyed-out box reads as "you can't" and this one means "you did".
func _lock_row(cb: CheckBox) -> void:
	if cb == null or not is_instance_valid(cb):
		return
	# `button_pressed`, not the no-signal setter: the row's green wash hangs off
	# `toggled` (see verify_row), and a rebuilt list has to repaint it.
	cb.button_pressed = true
	cb.disabled = true
	cb.add_theme_color_override("font_disabled_color",
		UITheme.SUCCESS.lerp(Color.WHITE, 0.55))
	cb.tooltip_text = "Done this game — it resolved when you confirmed it."

# Wire one row's box to the confirm. `key` is what GameLoop2 remembers it by (see
# row_answered); `_what` is the row's sentence (the confirm no longer prints it); `on_yes` is what
# resolving it actually does, and runs exactly once.
# `note` is the optional write-up the confirm also asks for: {read, write,
# placeholder}, the same accessors EnemyNoteModal is built on. Given one, the
# panel carries an editor under the question and saves it on Yes — a No throws it
# away with the panel, exactly as a No throws away the tick.
# `subject` BUILDS what the confirm is about (`confirm_subject`), once a time it
# asks. It used to be the control itself, made with the row: a No freed it, so the
# next tick asked about nothing, and a row never ticked left it behind for good on
# every repaint (the test bot, 29 Dec 2026: 5,399 orphans after two runs).
func _arm_row(cb: CheckBox, key: String, _what: String, on_yes: Callable,
		note: Dictionary = {}, subject: Callable = Callable()) -> void:
	if cb == null:
		return
	if GameLoop2.row_answered(key):
		_lock_row(cb)
		return
	cb.toggled.connect(func(on: bool) -> void:
		if not on or cb.disabled:
			return
		var editor: TextEdit = _note_editor(note) if not note.is_empty() else null
		# The two answers are named rather than written inline: `ask` takes the
		# note block AFTER them, and GDScript cannot parse an ordinary argument
		# following a multi-line lambda.
		var on_confirm := func() -> void:
			if not is_instance_valid(cb) or cb.disabled:
				return
			# The note is saved BEFORE the row resolves: `on_yes` can take the body
			# off the board and rebuild this list, and the editor is a child of a
			# panel the rebuild may take with it. And only when it CHANGED — a write
			# saves the whole stats file and fires `changed`, and most ticks are
			# confirmed without a word being typed.
			if editor != null and is_instance_valid(editor) \
					and editor.text != String(editor.get_meta("was", "")):
				var write: Callable = note["write"]
				write.call(editor.text)
			on_yes.call()
			_lock_row(cb)
		var on_no := func() -> void:
			if is_instance_valid(cb) and not cb.disabled:
				cb.button_pressed = false
		var about: Control = subject.call() if subject.is_valid() else null
		ConfirmPanel.ask(_page, CONFIRM_TITLE, "", "Yes, I did it",
			on_confirm, on_no, _confirm_extra(about, _note_block(editor))))

# WHAT THE CONFIRM IS ABOUT (the owner, 19 Dec 2026: "add the goal to the are you
# sure popup"). The title stays the one question; under it, the enemy's face, its
# name and the goal being claimed — so a press on the wrong row is caught by the
# question rather than after it. A body is drawn in the phase it is in.
const CONFIRM_PORTRAIT := 48

static func confirm_subject(image: Texture2D, who: String, goal: String) -> Control:
	var row := HBoxContainer.new()
	row.name = "ConfirmSubject"
	row.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	if image != null:
		var pic: TextureRect = UITheme.crisp_tex(image, CONFIRM_PORTRAIT)
		pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(pic)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	row.add_child(words)
	var name_l := Label.new()
	name_l.name = "Who"
	name_l.text = who
	name_l.add_theme_font_size_override("font_size", UITheme.FONT_SUB)
	name_l.add_theme_color_override("font_color", UITheme.GOLD)
	words.add_child(name_l)
	var goal_l := Label.new()
	goal_l.name = "Goal"
	goal_l.text = goal
	goal_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	goal_l.add_theme_font_size_override("font_size", UITheme.FONT_LABEL)
	words.add_child(goal_l)
	return row

# The subject for a body on the board (or one defeated this game), or null.
func _body_subject(instance: int) -> Control:
	var entry: Dictionary = GameLoop2.entry_for(instance)
	if entry.is_empty():
		entry = GameLoop2.ghost_for(instance)
	if entry.is_empty():
		return null
	return confirm_subject(GameLoop2.entry_image(entry), enemy_name_of(instance),
		GameLoop2.entry_goal(entry))

# The subject over the note field, as the confirm's one `extra`; either may be null.
static func _confirm_extra(subject: Control, note: Control) -> Control:
	if subject == null:
		return note
	if note == null:
		return subject
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", UITheme.GAP_LOOSE)
	box.add_child(subject)
	box.add_child(note)
	return box

# The note field inside a confirm, pre-loaded with whatever was already written
# about this pair — a row confirmed once is locked, but the same enemy at the same
# game comes round again in a later run and the note is the run's memory of it.
const NOTE_EDITOR_H := 92

func _note_editor(note: Dictionary) -> TextEdit:
	var edit := TextEdit.new()
	var read: Callable = note["read"]
	edit.text = String(read.call())
	edit.set_meta("was", edit.text)
	edit.placeholder_text = NOTE_PLACEHOLDER
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.custom_minimum_size = Vector2(0, NOTE_EDITOR_H)
	return edit

# The note field as the confirm mounts it, or null when there is none. No
# caption: the owner (17 Dec 2026) trimmed the confirm to its question, its
# buttons and a field that says "Notes..." in its own empty space.
func _note_block(editor: TextEdit) -> Control:
	return editor

# THE CONFIRM IS ITS QUESTION AND ITS BUTTONS (the owner, 17 Dec 2026: "it's got
# way too much text"). One title for every tick (enemy, level-up, status), no
# body, and the note field's placeholder is its only label.
const CONFIRM_TITLE := "Are you sure?"
const NOTE_PLACEHOLDER := "Notes..."

# The level-up's row key. One row, one character, one game — so it needs nothing
# in it to tell it apart from anything else.
const LEVELUP_KEY := "levelup"

# A masked character's level-up row key (Mysterious Mask, §3.1).
static func mask_levelup_key(id: StringName) -> String:
	return "%s:%s" % [LEVELUP_KEY, String(id)]

# ===========================================================================
# THE WINNING-RUN ROWS (§13, and the level-up in §3.1)
#
# The player's standing status goals and the character's level-up are the two
# things on this list that the hour at the game does not settle. Every other row
# is about the game in front of you — a body you cleared, an event goal you met —
# and resolves the second you confirm it. These two ask about
# a RUN: "on a winning run, beat every boss without getting hit" is not answered
# by anything that happens inside one game, and the moment there is an answer is
# the moment the game is handed in.
#
# So they behave like an ENEMY'S BONUS ROW rather than like an enemy's goal row:
#   * the box goes on and off freely, as many times as you like;
#   * there is no confirm, because there is nothing yet to take back;
#   * the report is what cashes it — GameLoop2._resolve_status_claims for the
#     status rows, the `leveled` branch of Overworld2's report for the level-up —
#     and an ESCAPE cashes them too, because an escape is a report.
#
# The tick itself lives in GameLoop2.armed_rows, so a repaint (this list is
# rebuilt whenever anything else on it changes) and a reload both keep it.
# ===========================================================================

# The header the section nests under, and THE ONLY PLACE THE CONDITION IS SAID.
# The rows under it carry their own sentence and nothing else: the prefix was on
# every one of them for a while, which put the condition three times into five
# lines of the narrowest column on the page and wrapped rows that had fitted.
# The indent is what ties a row to this line — that is what an indent is for.
#
# IT READS "When beating a game:" rather than "On a winning run:". "run" was
# doing two jobs in this project — the run you WIN, which is what settles
# everything under this header, and the run you happen to be playing when you
# tick an `any time` goal, which can be any run at all. Only the first is this
# section, so it is named after the thing that actually settles it.
#
# The two LEDGER lines say the same fact (`GameLoop2.BEATING_A_GAME`), and this
# is deliberately a separate literal rather than built from that one: the loop
# does not get to depend on the checklist and the checklist must not reach into
# the loop for a word. `test_overworld2.gd` asserts the two agree, so drift is a
# failing test rather than a header and a record that describe the same moment
# two different ways.
const WINNING_RUN_HEAD := "When beating a game:"

# THE OTHER SECTION HEAD, and the reason there are two of them.
#
# This list carries two kinds of objective and they are answered at two different
# moments. A ROW THE REPORT SETTLES — a status goal, the level-up, an event goal —
# arms and disarms as many times as the player likes and nothing happens
# until the game is handed in. A ROW ABOUT A BODY ON THE BOARD resolves the second
# it is confirmed: the enemy takes its hit, its loot lands on the square, and there
# are no take-backs. Read as one undifferentiated column those two read as the same
# promise, which is the thing this split exists to stop.
#
# THE SPLIT IS BY WHEN A ROW SETTLES, not by what kind of thing owns it — and
# that is a correction. This head used to say "Enemies", which grouped by OWNER:
# bodies here, everything else up there. That was fine while every body resolved
# on the spot, and stopped being fine when the sheet's `Ticked` column (§7.7)
# made 14 of the 111 bodies settle on the win instead. Those rows then sat under
# a header about bodies, a few lines below the header that names the exact moment
# they are answered, and nothing on them said which one they obeyed.
#
# So they moved up, and what is left under this head is the other half of the
# sheet's own vocabulary: the goals you can answer WHENEVER. Hence the name.
#
# A body loses nothing by moving. The pairing with the board is
# `bind_row_to_body`, which does not care where the row lives, and a body's
# clauses and bonuses travel with it (`_add_body_rows`).
#
# NOT INDENTED, and no colon on it: the rows below this one do not nest under it
# (see the block in populate_play_panel), so it is a label on a section rather than
# a sentence they complete.
const ANY_TIME_HEAD := "Any time:"

# THE LEDGER SAYS IT IN FULL, though (GameLoop2._record_player_objective and the
# level-up's line in Overworld2.report). The record of what a run has done is a
# flat list of sentences on another screen, with no header above them to inherit
# the condition from, so each line there carries its own.

# Is there nothing at all to put under WINNING_RUN_HEAD? Asked by both states of
# the panel, because the header and the four kinds of row under it have to appear
# and disappear together — a heading with nothing beneath it is a section the
# player scans for and does not find.
# THE BODIES COUNT TOO (§7.7). A run carrying no status goal and no level-up can
# still be standing in front of a `game beaten` body, and without that last term
# the header vanished out from over the one row that was under it.
func _settled_at_the_end_is_empty(ch: CharacterData, winning: Array) -> bool:
	return winning.is_empty() \
		and (ch == null or ch.level_up_condition == "") \
		and GameState.masked_character_data().is_empty() \
		and GameState.event_goals.is_empty() \
		and GameLoop2.claimed_event_goals.is_empty() \
		and _bodies_settled_at_the_end().is_empty()

# Wire one ARMED row. `key` is what GameLoop2 remembers the tick by — the status
# row's objective key, LEVELUP_KEY, or an event row's key.
#
# THE EVENT ROWS ARM THROUGH HERE TOO, which is why this is no longer only the
# winning-run rows' wiring. They used to confirm and resolve mid-game, which was
# the wrong shape: an event goal's claim is a reward for a game you have not
# finished yet. Everything on this list that the report settles now
# behaves the one way — on and off freely, nothing spent until the game is handed
# in — and the rows that resolve on the spot are exactly the ones about a body on
# the board.
func _arm_winning_row(cb: CheckBox, key: String) -> void:
	if cb == null:
		return
	# THE ROUND BOX (UITheme.check_icon's `armed` shape). Every box on this list
	# looked the same while meaning two different things: a square one RESOLVES
	# — confirm, the body takes its hit, no take-backs — and a round one only
	# holds a claim until the game is handed in. Applied here rather than at each
	# call site because this function IS the set of rows that arm: the status
	# goals, the level-up, the event rows, and the `game beaten` bodies.
	_round_box(cb)
	# ANSWERED UNDER THE OLD RULES. Before this rework these rows confirmed and
	# resolved mid-game, so a run saved mid-game by an older build can carry one
	# that already paid. It stays locked: it is a record, and re-arming it would
	# hand the report a second claim for a reward already taken.
	if GameLoop2.row_answered(key):
		_lock_row(cb)
		return
	cb.toggled.connect(func(on: bool) -> void:
		if cb.disabled:
			return
		if on:
			GameLoop2.arm_row(key)
		else:
			GameLoop2.disarm_row(key))
	# AFTER the connection, and through `button_pressed` rather than the no-signal
	# setter, so a rebuilt list repaints the row's green wash (which hangs off
	# `toggled`, see verify_row) instead of showing a ticked box in an untinted
	# row. Re-arming an already-armed key is a no-op.
	if GameLoop2.row_armed(key):
		cb.button_pressed = true

# ---------------------------------------------------------------------------
# The review in front of the report
#
# "✓ Completed Game" raises a confirm now, and what that confirm carries is the
# winning-run section again: every status goal and the level-up, with the box the
# player has been ticking all game and a NOTES field beside each one.
#
# THIS IS WHERE THOSE ROWS ARE LAST ASKABLE, which is the whole argument for
# putting them here. Everything else on the checklist resolves the moment it is
# confirmed, so its question has already been asked and answered by the time this
# button is pressed. The winning-run rows are the opposite: they have been armed
# and disarmed all game and nothing has happened yet, and pressing this button is
# the one irreversible thing about them. Asking "these are what you are claiming —
# yes?" over the top of it is the same safeguard every other row got at its own
# tick, arriving at the moment that is actually final for these.
#
# It is also the only place the NOTE can be asked for now. A note used to ride the
# level-up row's confirm; that confirm went with the arming rework, and a note
# field on a box you can untick is a question with no moment attached. This is the
# moment.
#
# THE BOXES ARE MIRRORS, not a second source of truth. Each one writes straight
# back to the checklist's own CheckBox, which is what `ticked_status_claims` and
# the report's `leveled` read — so a change made here is a change made on the
# list behind the panel, and cancelling leaves both exactly as they were.
# ---------------------------------------------------------------------------

const REVIEW_NOTE_W := 300
const REVIEW_ROW_H := 58

# The block, or null when this run has no winning-run rows at all — in which case
# the confirm is just the question, with nothing to review.
func winning_run_review() -> Control:
	# One review is ever up, so whatever the last one was holding is stale.
	_review_notes.clear()
	if winning_rows.is_empty():
		return null
	# No sub-header: the panel's own "Completion" title says what these are.
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	for row in winning_rows:
		var cb: CheckBox = row.get("check")
		if cb == null or not is_instance_valid(cb):
			continue
		col.add_child(_review_row(cb, String(row.get("label", "")),
			row.get("note", {}), row.get("mark", {})))
	return col

# THE PICTURE A REVIEW ROW LEADS WITH — the status's own symbol for a standing
# status goal, the character's icon for the level-up.
#
# The rows behind this panel have led with one for as long as the checklist has
# had portraits, and this panel — the last screen the player sees before the claim
# is irreversible — was the one place they were dropped, so the row that says
# "Bloodlust ×3 — …" here looked like a different row from the one carrying the
# Bloodlust symbol on the list behind it. Matching them is the whole of what makes
# the review readable as a mirror rather than as a fresh set of questions.
#
# A SECOND control rather than the list's own: the review is built when the confirm
# opens, and a Control moved out of the checklist would be missing from the list
# behind the panel and freed with the panel when it closes. `mark` carries the
# facts (which status, at what stack, on what clock — or which character) so this
# can build its own from them.
func _review_mark(mark: Dictionary) -> Control:
	if mark.is_empty():
		return null
	var ch: CharacterData = mark.get("character")
	if ch != null:
		return _character_icon_rect(ch)
	# A BODY'S GOAL settled by beating the game (§7.7) — its portrait, with the
	# phase art the board is showing rather than the sheet's phase 1.
	var e: GoalEnemyData = mark.get("enemy")
	if e != null:
		return _enemy_icon_rect(e, UITheme.GOLD, mark.get("image"))
	var sd: StatusData = mark.get("status")
	if sd == null:
		return null
	return _status_mark(sd, int(mark.get("stacks", 1)), StatusData.PLAYER,
		false, int(mark.get("games", 0)))

func _review_row(cb: CheckBox, label: String, note: Dictionary,
		mark: Dictionary = {}) -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UITheme.GAP_WIDE)

	var icon: Control = _review_mark(mark)
	if icon != null:
		line.add_child(icon)

	var mirror := CheckBox.new()
	mirror.text = label
	mirror.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mirror.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mirror.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	# A LOCKED row is shown and not offered: it resolved under the old rules (see
	# _arm_winning_row) and this panel must not hand the report a second claim for
	# a reward already taken.
	mirror.set_pressed_no_signal(cb.button_pressed)
	mirror.disabled = cb.disabled
	mirror.toggled.connect(func(on: bool) -> void:
		if is_instance_valid(cb) and not cb.disabled:
			cb.button_pressed = on)
	line.add_child(mirror)

	# …and the note beside it, which is the half this panel exists to make
	# reachable at all. A row with no game behind it (a headless caller, a run
	# between games) has nothing to key a note on and simply gets no field.
	if note.is_empty():
		return line
	var edit := TextEdit.new()
	var read: Callable = note["read"]
	edit.text = String(read.call())
	edit.set_meta("was", edit.text)
	edit.set_meta("write", note["write"])
	edit.placeholder_text = String(note.get("placeholder", ""))
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.custom_minimum_size = Vector2(REVIEW_NOTE_W, REVIEW_ROW_H)
	_review_notes.append(edit)
	line.add_child(edit)
	return line

# The note editors the open review is holding, so `save_review_notes` can walk
# them on Yes. Cleared when a review is built, since only one is ever up.
var _review_notes: Array = []

# Write back every note the player touched. ONLY the ones that CHANGED: a write
# saves the whole stats file and fires `changed`, and most reports are confirmed
# without a word being typed.
func save_review_notes() -> void:
	for edit in _review_notes:
		if edit == null or not is_instance_valid(edit):
			continue
		if edit.text == String(edit.get_meta("was", "")):
			continue
		var write: Callable = edit.get_meta("write")
		if write.is_valid():
			write.call(edit.text)
	_review_notes.clear()

func drop_review_notes() -> void:
	_review_notes.clear()

# Whose body an instance is, for a confirm that has to name it. Reads the ghost
# too, so a row about an enemy you already killed still says who it was.
func enemy_name_of(instance: int) -> String:
	var entry: Dictionary = GameLoop2.entry_for(instance)
	if entry.is_empty():
		entry = GameLoop2.ghost_for(instance)
	# The BODY's name: a phase can be somebody else (§7.6).
	var who: String = GameLoop2.entry_name(entry)
	return who if who != "" else "it"

# Rebuild the list once the frame that changed it is over. THROUGH THE PAGE, not
# through this object: a deferred call carries only an object id, Godot drops one
# whose object has gone, and the page is a Node whose lifetime the engine tracks —
# while this is a RefCounted the page holds, which can be released between the
# call being queued and the frame ending. That is what the crash was.
# --- a completed goal sinks (§2.1) -----------------------------------------
#
# The rows held back for the bottom of the list, in the order they were built.
# Filled during populate_play_panel and emptied by _flush_sunk at the end of it,
# so nothing outlives one build.
var _sunk: Array = []

# Add one checklist row — or hold it back for the bottom.
#
# ONCE A ROW IS ANSWERED IT IS A RECORD, NOT A QUESTION. Left where it was, it is
# a line the player re-reads every time they scan the list for what is still to
# do, and the list is longest exactly when they have done the most. So an answered
# level-up / status / event row drops under everything still open.
#
# THE ENEMIES DO NOT SINK, and that is the exception the rule needs rather than an
# oversight. A body with more Health than one goal completion can take
# (GameLoop2.effective_health — an Alien-Baby board is the case) has been ANSWERED
# without being FINISHED: it is still standing, still walking, still on the board
# beside the list, and its row is about something the player can still see. A body
# that DID go down leaves the stack entirely and comes back as a ghost row, which
# sinks with the rest — so "cleared enemies at the bottom" falls out of the same
# rule without the enemy rows needing to know about it.
# How far a row that belongs to the row above it is pushed in. Small on purpose:
# it has to read as nesting without narrowing the row enough to wrap another line
# out of the sentence in it — the left column is 612px of a 625px window
# (test_overworld2's _assert_fits), and height is the budget that is actually tight.
const NEST_INDENT := 18

func _add_row(node: Control, sunk: bool = false, nested: bool = false) -> void:
	if node == null:
		return
	# A NESTED ROW IS INDENTED UNDER THE ONE IT BELONGS TO. The status rows a body
	# carries — its `instead`, its bonuses, the ones a boss voids — used to sit flush
	# with the enemy rows, so a bonus hanging off the Maggot looked like a
	# top-level objective that happened to be listed after it. The indent is the
	# whole of what says "this one is the Maggot's".
	var added: Control = node
	if nested:
		var pad := MarginContainer.new()
		pad.add_theme_constant_override("margin_left", NEST_INDENT)
		pad.add_child(node)
		added = pad
		# Kept in its parent's column when the list flows into two (ChecklistFlow).
		pad.set_meta(&"nested", true)
	if sunk:
		_sunk.append(added)
	else:
		_box.add_child(added)

# Everything held back, under everything else, in build order.
func _flush_sunk() -> void:
	for node in _sunk:
		if node != null and is_instance_valid(node):
			_box.add_child(node)
	_sunk.clear()

# ONE REBUILD OWED, HOWEVER MANY ASK. A single tick can reach this from several
# places (the row, the goal it completes, the body it defeats), and each used to
# queue a rebuild of its own — the whole list built three and four times over at
# the end of the frame, 5,000 nodes at a time on a crowded board (the play bot,
# 4 Dec 2026). The first asks; the rest find it already owed.
var _rebuild_owed: bool = false

func _rebuild_soon() -> void:
	if _rebuild_owed or _page == null or not is_instance_valid(_page):
		return
	_rebuild_owed = true
	_rebuild_now.call_deferred()

func _rebuild_now() -> void:
	_rebuild_owed = false
	if _page != null and is_instance_valid(_page):
		_page._populate_play_panel()

# Everything a resolved row has in common on the page: say what happened, and
# repaint the board, which may have just lost a body and gained a piece of loot.
func _announce(line: String, color: Color) -> void:
	GameLog.add(line, color)
	Notifications.notify(line, color)
	if _page == null or not is_instance_valid(_page):
		return
	_page.refresh_board()
	_page._refresh_stats()

func _free_detached() -> void:
	for holder in _detached:
		if is_instance_valid(holder):
			(holder as Node).queue_free()
	_detached.clear()

# Inline rather than `_free_detached()`: a method called from an object's own
# PREDELETE finds `self` already null.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for holder in _detached:
			if is_instance_valid(holder):
				(holder as Node).queue_free()

func reset_state() -> void:
	# A group's off-tree boxes go with the rows they stood behind (_group_boxes).
	_free_detached()
	# The rows are about to be freed, and with them every paint bound to a body.
	# Nothing is lit on a list that no longer exists, so the board is told too.
	row_paints.clear()
	if not lit_instances.is_empty():
		lit_instances = {}
		if _page != null and is_instance_valid(_page) and _page._board != null:
			_page._board.highlight([])
	fulfil_checks.clear()
	status_goal_checks.clear()
	winning_rows.clear()
	bonus_checks.clear()
	trigger_checks.clear()
	every_game_checks.clear()
	instead_checks.clear()
	weapon_checks.clear()
	event_goal_checks.clear()
	goal_launchers.clear()
	row_launchers.clear()
	# A GROUP'S PICK STILL OPEN ON THE BOARD is about boxes this rebuild frees, so
	# a click on it would press nothing: it goes with them.
	if _launch_revert.is_valid():
		_launch_revert = Callable()
		if _page != null and is_instance_valid(_page) and _page.has_method("cancel_owned_pick"):
			_page.cancel_owned_pick()
	# Rows held back for the bottom belong to ONE build. A build that never reached
	# its flush must not hand its leftovers to the next one.
	_sunk.clear()
	levelup_check = null
	mask_levelup_checks.clear()
	_card_memo = null

# A STATUS'S HOVER CARD, BUILT ONCE PER REBUILD AND SHARED (5 Dec 2026). Every
# status chip on this list carries its card, built when the row is: on a 92-body
# board that was ~460 cards, ~20 ms of a rebuild, for a few dozen different ones
# (twenty bodies Marked ×1 all carry the same card). The card depends only on its
# arguments and on the run, which does not move while the list is being built, so
# a rebuild keeps each one it has made (`populate_play_panel` and
# `populate_standing` switch this on for their length; null = off, built fresh).
# Nothing writes to a card once attached, so the nodes can share one.
var _card_memo = null

func _status_card(status: StatusData, which: StringName, stacks: int,
		nullified: bool, games: int, any_time: bool) -> Dictionary:
	if _card_memo == null:
		return status.hover_card(which, stacks, nullified, games, any_time)
	var key: String = "%s|%s|%d|%d|%d|%d" % [String(status.id), String(which), stacks,
		int(nullified), games, int(any_time)]
	if not (_card_memo as Dictionary).has(key):
		_card_memo[key] = status.hover_card(which, stacks, nullified, games, any_time)
	return _card_memo[key]

# The checklist while you're CHOOSING: the goals already on you — the character's
# level-up challenge, and every follower's outstanding goal (any of which you may
# clear during whatever game you pick next, §2). Answering "what do I need to do?"
# belongs BEFORE you commit to a game, not only after, so the panel keeps its place
# beside the board instead of appearing out of nowhere on pick.
#
# Read-only by design: there is nothing to report until a game is in play, so these
# are rows rather than tick boxes.
func populate_standing() -> void:
	var sig: String = _standing_checklist_sig()
	if sig == _sig and _box.get_child_count() > 0:
		return
	_sig = sig
	_page._clear(_launch)
	_page._clear(_box)
	reset_state()
	_card_memo = {}
	_box.add_child(_verify_head_row("Goals"))

	# THE SAME TWO SECTIONS THE REPORT STEP DRAWS, in the same order and with the
	# same headers (see the block above WINNING_RUN_HEAD): the goals the report
	# settles, and the bodies on the board. These are one list in two states, and a
	# section that moved between them would be a section the player has to find
	# twice.
	#
	# THE WINNING-RUN SECTION: the player's standing status buffs (§13) and the
	# character's level-up, under one header and nested under it. Both are goals
	# that belong to no enemy and to no particular game — what they need is a run
	# taken all the way to a win — and saying that once above them is how this list
	# stops reading as a list of things the NEXT game could settle.
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	var winning: Array = GameState.status_objectives()
	if not _settled_at_the_end_is_empty(ch, winning):
		_box.add_child(_verify_head(WINNING_RUN_HEAD))
	for row in winning:
		var sd: StatusData = row["status"]
		var stacks: int = int(row["stacks"])
		var pgames: int = int(row.get("games", 0))
		_add_row(_objective_row(
			"%s %s%s" % [_status_prefix(sd, stacks),
				sd.objective_text(StatusData.PLAYER, stacks),
				StatusData.clock_suffix(pgames)],
			_status_row_tint(sd), null, 0,
			_status_mark(sd, stacks, StatusData.PLAYER, false, pgames)), false, true)
	if ch != null and ch.level_up_condition != "":
		# THE CONDITION ONLY, on this list. The report step's version of this row
		# quotes the reward inline (`→ Gain +1 Small Chest and +1 Scramble`) because
		# that is the moment you decide whether to tick it. Here the heading is "What
		# you need to do", and the reward is not part of the doing — it is a payoff
		# you read once a run and then remember. It cost a WRAPPED LINE on the one
		# page the overworld has the least room on: the left column is 612px of a
		# 625px window (test_overworld2's _assert_fits), and both halves of this row
		# on one line pushed the condition onto a second.
		#
		# The character's face takes that room instead, leading the row the way an
		# enemy's leads a follower's and a status symbol leads a status's — this is
		# their standing challenge. The reward is still one hover away, on the
		# portrait.
		var lu_row: Control = _objective_row("Level up — %s" % ch.level_up_condition,
			UITheme.GOLD, _character_icon_rect(ch, UITheme.GOLD))
		if ch.level_up_reward != "" and ch.level_up_reward.to_upper() != "N/A":
			lu_row.tooltip_text = "%s — level up here and it pays %s." % [
				ch.display_name, ch.level_up_reward]
		_add_row(lu_row, false, true)
	for mch in GameState.masked_character_data():
		var m_row: Control = _objective_row("Level up as %s — %s" % [mch.display_name,
			mch.level_up_condition], UITheme.GOLD, _character_icon_rect(mch, UITheme.GOLD))
		if mch.level_up_reward != "" and mch.level_up_reward.to_upper() != "N/A":
			m_row.tooltip_text = "%s — worn off a Mysterious Mask. Level up here and it pays %s." % [
				mch.display_name, mch.level_up_reward]
		_add_row(m_row, false, true)

	# Event goals, read-only (docs/event-sheet-authoring.md §5). These
	# have to be here and not only on the report step: an event fires the moment a
	# game is beaten, and the goal it hands over lands while the player is still
	# looking at the OFFERING. Listing it only once a game is picked meant taking
	# on "beat a game in 1 attempt" and then being shown nothing about it until
	# after the decision it was supposed to inform.
	for goal in GameState.event_goals:
		var left: int = int(goal.get("games_left", 0))
		_add_row(_objective_row("Event goal — %s   → %s   (%d %s left)" % [
			goal.get("condition", ""), goal.get("effects_text", ""),
			left, "game" if left == 1 else "games"], UITheme.ACCENT), false, true)


	# THE BODIES THE WIN SETTLES, under the header that names that moment — the
	# same split the report step makes (§7.7), because these are one list in two
	# states and a row that changed section between them would be a row the player
	# has to find twice. Read-only here, like everything else on this list.
	_add_body_groups(_bodies_settled_at_the_end(), true, true)

	# Followers, tinted the way the board tints them: the ones in the front column
	# are the goals worth clearing first, because they hit next game.
	if not _bodies_settled_now().is_empty() or not WeaponSystem.carried().is_empty():
		_box.add_child(_verify_head(ANY_TIME_HEAD))
	# Each carried weapon's goal, read-only — what the next game can charge it with.
	for carried in WeaponSystem.carried():
		var w: WeaponData = WeaponSystem.def(carried["entry"])
		_add_row(_objective_row("%s — %s   → +1 Charge (%d / %d)" % [w.goal, w.display_name,
			WeaponSystem.charges_of(carried["entry"]), WeaponSystem.max_charges(carried["entry"])],
			WeaponSystem.WEAPON_COLOR,
			UITheme.crisp_tex(LootPassives.load_weapon_art(w), PORTRAIT_SIZE)), false, true)
	_add_body_groups(_bodies_settled_now(), false, true)

	if GameLoop2.stack.is_empty() and GameState.status_objectives().is_empty():
		var none := _verify_head("Nothing is following you — pick a game and take on its goal.")
		_box.add_child(none)
	_card_memo = null

# ONE FOLLOWER'S ROWS ON THE STANDING LIST, read-only. `at_the_end` is whether
# the win is what settles its goal (§7.7) — the rows are otherwise identical, and
# only the tint and the leading mark differ, because this list has no boxes to
# tell the two kinds apart by behaviour.
func _add_standing_body_row(entry: Dictionary, at_the_end: bool = false) -> void:
	var e: GoalEnemyData = entry["enemy"]
	var urgent: bool = GameLoop2.in_front(entry)
	var tint: Color = UITheme.DANGER if urgent else UITheme.GOLD.lerp(UITheme.TEXT, 0.4)
	# A `game beaten` body is NEVER tinted as urgent, whatever column it stands in.
	# The DANGER tint means "this one hits next game unless you clear it", and the
	# whole point of these is that clearing them is not something this game can do
	# — colouring one red would be telling the player to hurry at a row that
	# cannot be hurried.
	if at_the_end:
		tint = UITheme.GOLD
	# Goal first, then whose it is — same order as the report step, since these
	# are the same list in two states and the goal is what's being read for.
	# "dmg N" in words: the board's ⚔ badge is a fine-detail glyph that reads as
	# an ✕ at list-row sizes.
	var inst: int = int(entry.get("instance", 0))
	# HOW FAR UP A COUNTED GOAL YOU ALREADY ARE (§7.7), on the list that is read
	# BEFORE a game is chosen. The tally persists across games because the body
	# does, so "2 of 3" is the standing fact about this follower in exactly the
	# way its goal and its damage are — and it is the number that decides
	# whether this is the body worth finishing next.
	var tally: String = ""
	var phase: int = int(entry.get("phase", 0))
	if e != null and e.is_counted(phase):
		tally = "   (%d / %d done)" % [int(entry.get("progress", 0)),
			e.count_target(phase)]
	_box.add_child(_objective_row(
		"%s — %s%s%s   (dmg %d)" % [GameLoop2.goal_text_for(entry),
			"🌀 " if GameLoop2.is_rift_body(entry) else "", e.display_name, tally,
			GameLoop2.enemy_damage(entry)],
		tint, _enemy_icon_rect(e, tint, GameLoop2.entry_image(entry)), inst,
		_finish_mark() if at_the_end else null))
	_add_standing_addons(entry)

# A follower's ways out and bonuses on the standing list, read-only, under its
# row. `group`: drawn once for a group of alike followers, lighting them all.
func _add_standing_addons(entry: Dictionary, group: Array = []) -> void:
	var inst: int = int(entry.get("instance", 0)) if group.is_empty() else 0
	var bind := func(row: Control) -> Control:
		if not group.is_empty():
			_bind_group(row, row.get_meta(&"paint"), group)
		return row
	# The way out of that goal, if something burned this body (§13) — read here
	# rather than only on the report step, because it is a reason to play the
	# next game differently and this list is what is read before choosing one.
	var any_time: bool = GameLoop2.answered_any_time(entry)
	for alt in GameLoop2.alternatives_for(entry):
		var asd: StatusData = alt["status"]
		var astacks: int = int(alt["stacks"])
		var agames: int = int(alt.get("games", 0))
		_add_row(bind.call(_objective_row("%s or instead: %s%s" % [
			_status_prefix(asd, astacks),
			asd.alternative_text(StatusData.ENEMY, astacks, any_time),
			StatusData.clock_suffix(agames)],
			UITheme.GOLD.lerp(UITheme.TEXT, 0.3), null, inst,
			_status_mark(asd, astacks, StatusData.ENEMY, false, agames, any_time))),
			false, true)
	# …and the ones a boss is ignoring, said rather than left out (see
	# _add_instead_rows, which draws the same line on the report step).
	for dead in GameLoop2.nullified_alternatives_for(entry):
		_add_row(bind.call(_nullified_row(dead, inst)), false, true)
	for bonus in GameLoop2.bonus_objectives_for(entry):
		var sd: StatusData = bonus["status"]
		var stacks: int = int(bonus["stacks"])
		var bgames: int = int(bonus.get("games", 0))
		_add_row(bind.call(_objective_row(
			"%s %s%s" % [_status_prefix(sd, stacks),
				sd.objective_text(StatusData.ENEMY, stacks, any_time),
				StatusData.clock_suffix(bgames)],
			UITheme.GOLD.lerp(UITheme.TEXT, 0.3), null, inst,
			_status_mark(sd, stacks, StatusData.ENEMY, false, bgames, any_time))),
			false, true)

# A GROUP OF IDENTICAL FOLLOWERS on the standing list: one row, ×N, tinted urgent
# when any of them is on the front line (that is the one that hits next).
func _add_standing_group_row(group: Array, at_the_end: bool = false) -> void:
	var first: Dictionary = group[0]
	var e: GoalEnemyData = first["enemy"]
	var urgent: bool = false
	for entry in group:
		urgent = urgent or GameLoop2.in_front(entry)
	var tint: Color = UITheme.DANGER if urgent else UITheme.GOLD.lerp(UITheme.TEXT, 0.4)
	if at_the_end:
		tint = UITheme.GOLD
	var row: Control = _objective_row(
		"%s — %s%s   (dmg %d each)" % [GameLoop2.goal_text_for(first),
			"🌀 " if GameLoop2.is_rift_body(first) else "", e.display_name,
			GameLoop2.enemy_damage(first)],
		tint, _enemy_icon_rect(e, tint, GameLoop2.entry_image(first)), 0,
		_finish_mark() if at_the_end else null)
	var line: HBoxContainer = row.get_child(0)
	line.add_child(_count_chip(group.size(), 0, tint))
	# Straight after the portrait (and the flag), before the sentence.
	line.move_child(line.get_child(line.get_child_count() - 1),
		line.get_child_count() - 2)
	_bind_group(row, row.get_meta(&"paint"), group)
	_box.add_child(row)
	_add_standing_addons(first, group)

# Everything the standing checklist draws, as one string — the guard for the
# rebuild above (see the repaint-guard block near the top of the file).
#
# It quotes the SAME calls the rebuild does rather than a summary of them
# (`goal_text_for` is the row's actual text, `in_front` is its tint), so a row
# whose wording changes for any reason at all changes the signature with it. That
# costs those calls twice on a rebuild, which is fine: they are string work, and
# what a rebuild actually pays for is the Labels.
#
# `_launch` is not represented because this function always leaves it empty —
# only the report step (populate_play_panel) puts anything in it.
# --- the report step going stale under the player -------------------------
#
# THE CHECKLIST IS A LIST OF GOALS, AND THE GOALS CAN CHANGE MID-GAME. A D10
# re-rolls every non-boss body where it stands (GameLoop2.reroll_enemies), a
# Scroll of Create Monster conjures one onto the stack, a bomb takes one off — and
# the report step was built once, when the game was taken, and never looked again.
# So a player who spent a die to escape a goal they could not do went on being
# asked about that goal by a list describing a board that no longer existed.
#
# It was not an oversight so much as a deliberate omission grown stale:
# `Overworld2._refresh` skips this panel on purpose, because it holds the player's
# TICKS and a repaint that dropped them would be worse than a list a step behind.
# That reasoning stopped applying when the rows learned to RESOLVE THEMSELVES —
# a confirmed row is recorded in `GameLoop2.answered_rows`, not in its checkbox
# (see the block above _lock_row), so a rebuild re-locks everything that was
# answered and loses only ticks that never existed. Rebuilding is safe now; what
# was missing was a way to know when it is warranted.
#
# Hence a signature of WHAT THE ROWS SAY. Deliberately not `_standing_checklist_sig`
# itself, close as the two are: that one includes `in_front`, which changes every
# time the board advances, so a lost run would rebuild the panel under the player
# once a turn for a list whose words had not changed at all.
func _play_panel_sig() -> String:
	var parts: PackedStringArray = PackedStringArray()
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	if ch != null:
		parts.append("%s/%s" % [ch.level_up_condition, ch.level_up_reward])
	parts.append("masks:%s" % str(GameState.masked_characters))
	parts.append(str(GameState.event_goals))
	# The ✓ button at the head of the list wears the count, so a goal ticked into
	# the ledger has to be a reason to repaint — otherwise the guard holds a "3
	# done" button over a run that has done four.
	parts.append("done:%d" % GameLoop2.completed_goals.size())
	# A weapon taken, lost or charged changes its row (docs/loot-passives.md §12).
	for carried in WeaponSystem.carried():
		parts.append("w%d:%s:%d" % [WeaponSystem.uid_of(carried["entry"]),
			String(carried["entry"].get("id", "")), WeaponSystem.charges_of(carried["entry"])])
	for row in GameState.status_objectives():
		# The KEY, not the id: two rows of the same status differ only by instance,
		# and a signature that could not see the difference would leave the panel
		# showing one of them after the other expired.
		parts.append("%s:%d" % [String(row["key"]), int(row["stacks"])])
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry["enemy"]
		# The enemy's ID, not only its name: a re-roll that landed on a different
		# body with the same name is still a different goal, and the id is the only
		# thing that cannot collide.
		# …and how far up a COUNTED goal it has been ticked (§7.7). The tally is on
		# the row, so a press of `+` has to be a reason to repaint — otherwise the
		# guard holds a "1 / 3" over a body the player has already reported twice.
		parts.append("%d:%s:%s:%d" % [int(entry.get("instance", 0)),
			String(e.id) if e != null else "", GameLoop2.goal_text_for(entry),
			int(entry.get("progress", 0))])
		for alt in GameLoop2.alternatives_for(entry):
			parts.append("/%s:%d" % [String((alt["status"] as StatusData).id),
				int(alt["stacks"])])
		for bonus in GameLoop2.bonus_objectives_for(entry):
			parts.append("+%s:%d" % [String((bonus["status"] as StatusData).id),
				int(bonus["stacks"])])
	return "|".join(parts)

# Does the report step describe a board that has since changed? False when there
# is no report step up — the standing list has its own guard and this must not
# speak for it.
func play_panel_stale() -> bool:
	if _page == null or not is_instance_valid(_page) or _page._chosen.is_empty():
		return false
	return _play_sig != _play_panel_sig()

func _standing_checklist_sig() -> String:
	var parts: PackedStringArray = PackedStringArray()
	var ch: CharacterData = Data.get_character2(GameState.character_id)
	if ch != null:
		parts.append("%s/%s" % [ch.level_up_condition, ch.level_up_reward])
	parts.append("masks:%s" % str(GameState.masked_characters))
	parts.append(str(GameState.event_goals))
	# The ✓ button at the head of the list wears the count, so a goal ticked into
	# the ledger has to be a reason to repaint — otherwise the guard holds a "3
	# done" button over a run that has done four.
	parts.append("done:%d" % GameLoop2.completed_goals.size())
	# A weapon taken, lost or charged changes its row (docs/loot-passives.md §12).
	for carried in WeaponSystem.carried():
		parts.append("w%d:%s:%d" % [WeaponSystem.uid_of(carried["entry"]),
			String(carried["entry"].get("id", "")), WeaponSystem.charges_of(carried["entry"])])
	for row in GameState.status_objectives():
		# The KEY, not the id: two rows of the same status differ only by instance,
		# and a signature that could not see the difference would leave the panel
		# showing one of them after the other expired.
		parts.append("%s:%d" % [String(row["key"]), int(row["stacks"])])
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry["enemy"]
		# …and the counted goal's tally, which this list now prints (§7.7) and which
		# therefore has to be a reason to repaint, the same as the goal text is.
		parts.append("%d:%s:%s:%d:%s:%d" % [int(entry.get("instance", 0)),
			GameLoop2.goal_text_for(entry), e.display_name, GameLoop2.enemy_damage(entry),
			str(GameLoop2.in_front(entry)), int(entry.get("progress", 0))])
		for alt in GameLoop2.alternatives_for(entry):
			parts.append("/%s:%d" % [String((alt["status"] as StatusData).id),
				int(alt["stacks"])])
		for bonus in GameLoop2.bonus_objectives_for(entry):
			parts.append("+%s:%d" % [String((bonus["status"] as StatusData).id),
				int(bonus["stacks"])])
	return "|".join(parts)

# --- the checklist and the board, pointing at each other -------------------
#
# A goal on the checklist and a body on the board are the same fact written
# twice, and until now nothing said which line went with which enemy: a list of
# four goals beside a board of four bodies left the player matching them up by
# name. So the pair is LIT FROM EITHER END. Hovering a goal row brightens the
# enemies it belongs to; hovering an enemy brightens its row. One binding does
# both directions, because they are the same relation read from opposite sides.
#
# `instance` 0 means the row belongs to no body (the level-up challenge, an event
# goal, a player status): those rows bind nothing and stay inert.

# Bind one checklist row to one body. `paint` is called with whether the row
# should read as lit; it is kept per instance so the board's hover can find it.
#
# Call this once the row is FULLY BUILT: the whole row is the hover target, and
# what makes that work is walking what is actually in it.
func bind_row_to_body(row: Control, instance: int, paint: Callable) -> void:
	if instance <= 0:
		return
	var rows: Array = row_paints.get(instance, [])
	rows.append(paint)
	row_paints[instance] = rows
	# The frame passes its clicks on, as it always has — it is a highlight, not a
	# button, and the page under it scrolls.
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	_bind_hover(row, func(): light_bodies([instance]), func(): light_bodies([]))


# Hover on a ROW, not on the sliver of it nothing else claimed.
#
# Godot sends mouse_entered to the ONE control under the cursor — a MOUSE_FILTER
# PASS ancestor hears nothing while a STOP child has the pointer. A checklist row
# is a frame containing a full-width CheckBox and a Notes button, both STOP, so
# binding the frame alone left the goal lighting its enemy only from the two or
# three pixels of padding around the box: hover the row anywhere a player would
# actually aim and nothing happened. So every descendant carries the same pair.
#
# The exit is positional rather than a plain "leave one of them": crossing from
# the checkbox to the Notes button fires an exit and an enter in the same frame,
# and treating that as a departure made the highlight flicker along the row. If
# the pointer is still inside the frame, the row was never left.
func _bind_hover(frame: Control, on_enter: Callable, on_exit: Callable) -> void:
	var leave := func() -> void:
		if not is_instance_valid(frame) or not frame.get_global_rect().has_point(
				frame.get_global_mouse_position()):
			on_exit.call()
	for node in hover_targets(frame):
		if node.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			# A Label is IGNORE by default and never reports anything; it is also
			# most of a checklist row's width. PASS lets it report the hover while
			# still handing the click to whatever is underneath.
			node.mouse_filter = Control.MOUSE_FILTER_PASS
		node.mouse_entered.connect(on_enter)
		node.mouse_exited.connect(leave)


# `frame` and every Control under it.
func hover_targets(frame: Control) -> Array:
	var out: Array = [frame]
	for child in frame.get_children():
		if child is Control:
			out.append_array(hover_targets(child))
	return out

# Light `instances` on the BOARD (and, so the two halves never disagree, the rows
# that belong to them). Passing [] clears.
func light_bodies(instances: Array) -> void:
	var want: Dictionary = {}
	for inst in instances:
		want[int(inst)] = true
	if want == lit_instances:
		return
	var touched: Dictionary = lit_instances.duplicate()
	for inst in want:
		touched[inst] = true
	lit_instances = want
	for inst in touched:
		for paint in row_paints.get(inst, []):
			if (paint as Callable).is_valid():
				(paint as Callable).call(lit_instances.has(inst))
	if _page._board != null:
		_page._board.highlight(lit_instances.keys())

# The other direction: the mouse crossed a body on the board.
func on_enemy_hovered(instance: int, hovered: bool) -> void:
	light_bodies([instance] if hovered else [])

# One read-only checklist row: the same frame the tick-box rows use, without the
# box, so the standing list and the report step read as the same list in two
# states. `icon` is the enemy's portrait, when the row belongs to a body
# (_enemy_icon_rect); `instance` is that body on the board, which is what pairs the
# row with the enemy in both directions (bind_row_to_body).
# The line a burned BOSS gets where an ordinary body would get a tick box: what
# the status promises, and the one sentence saying why it is not on offer here.
# Read-only on purpose — there is nothing to claim, and a box that could be ticked
# and did nothing would be a worse lie than the silence this replaces.
func _nullified_row(row: Dictionary, instance: int = 0) -> Control:
	var sd: StatusData = row["status"]
	var stacks: int = int(row["stacks"])
	return _objective_row("%s or instead: %s  —  nullified: a boss comes off the board on its goal alone" % [
		_status_prefix(sd, stacks), sd.alternative_text(StatusData.ENEMY, stacks)],
		UITheme.TEXT_FAINT, null, instance,
		_status_mark(sd, stacks, StatusData.ENEMY, true))

# `icon` is the enemy's portrait chip when the row belongs to a body, built by the
# caller (_enemy_icon_rect) rather than passed as a texture, because what it
# carries — its frame colour, whether it says "Boss" — is a fact about the enemy
# and not about the row.
func _objective_row(text: String, color: Color, icon: Control = null,
		instance: int = 0, mark: Control = null) -> Control:
	text = text.strip_edges()
	var wrap := PanelContainer.new()
	# Quiet at rest, as verify_row's rows are: parchment on a hairline, the row's
	# colour kept for the hover and for a warning (DANGER) or a faded row.
	var warns: bool = color == UITheme.DANGER or color == UITheme.TEXT_FAINT
	var text_color: Color = color if warns else UITheme.TEXT
	var idle: StyleBox = UITheme.flat(Color(UITheme.BG, 0.6), 5, 4, 1,
		color.lerp(UITheme.BORDER, 0.35) if warns else UITheme.BORDER)
	var lit: StyleBox = UITheme.flat(color.lerp(UITheme.BG, 0.78), 5, 4, 2,
		color.lerp(Color.WHITE, 0.35))
	wrap.add_theme_stylebox_override("panel", idle)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	wrap.add_child(line)
	if icon != null:
		line.add_child(icon)
	if mark != null:
		line.add_child(mark)
	var l := Label.new()
	l.text = "•  " + text
	l.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	l.add_theme_color_override("font_color", text_color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(l)
	# Bound last: the hover covers what is IN the row, so the row has to be in it.
	var paint := func(is_lit: bool) -> void:
		if is_instance_valid(wrap):
			wrap.add_theme_stylebox_override("panel", lit if is_lit else idle)
	# Kept on the row so a GROUP row (_add_standing_group_row) can bind the same
	# paint to every body it stands for.
	wrap.set_meta(&"paint", paint)
	bind_row_to_body(wrap, instance, paint)
	return wrap

# EVERY BODY'S PORTRAIT RIDES ITS ROW, not just a boss's.
#
# Only bosses used to get one, on the reasoning that a boss is the one thing on
# this list that isn't just another line of text. True of a boss, and it turned
# out to be the wrong conclusion: the board beside this list draws every enemy as
# a PICTURE, and the list drew every enemy as a NAME, so pairing a row with the
# body it belongs to meant reading a proper noun off one and matching it to art on
# the other. The lit-pair highlight (bind_row_to_body) papered over that for the
# one row the mouse is on; the other four were still a name-matching exercise. Now
# the two halves say the same thing in the same way, and the boss keeps what was
# actually its own — the orange frame and the "Boss" label on it.
const PORTRAIT_SIZE := 26

# THE WIDTH OF A ROW'S LEADING SLOT, so the boxes line up down the column.
#
# The rows in the winning-run section lead with three different things — a
# status's 22px symbol chip, the character's face, and a body's portrait with its
# flag badge — and each brought its own width, so the three boxes that all do the
# same job sat at three different x. MEASURED, not guessed: the symbol chip and
# the character icon both put their box at x=81 on a 1280x720 render, and this is
# the width that puts a badged portrait there too.
const LEAD_COLUMN_W := 44

# The badge pinned into a portrait's corner. Small on purpose: it marks the
# picture, it does not compete with it.
const BADGE_SIZE := 14

# The portrait chip for one enemy, or null when there is no art to show (and the
# row then reads exactly as it did before). A boss is framed in the board's own
# boss orange and says so; everything else takes the row's tint, dimmed, so a
# checklist of five bodies doesn't read as five alarms.
# `art` overrides the sheet's picture, for a multi-phase boss (§7.6): the body
# standing there is on its second or third phase and wears a different portrait,
# and this chip sits right beside the phase's goal.
func _enemy_icon_rect(enemy: GoalEnemyData, tint: Color = UITheme.TEXT,
		art: Texture2D = null) -> Control:
	var picture: Texture2D = art if art != null else (enemy.image if enemy != null else null)
	if enemy == null:
		return null
	var boss: bool = enemy.is_boss()
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.BG, 4, 2, 1, tint.lerp(UITheme.BORDER, 0.45)))
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.tooltip_text = ("Boss — %s" % enemy.display_name) if boss else enemy.display_name
	if picture != null:
		frame.add_child(UITheme.crisp_tex(picture, PORTRAIT_SIZE))
	else:
		# NO PICTURE, and the chip is built anyway — as the body's INITIAL, the
		# same placeholder the board draws. This used to return null, which cost
		# more than a picture: the buff strip (§13) hangs UNDER this chip, so an
		# artless body's statuses had nowhere to be drawn and its row silently
		# stopped saying what the board was saying. Most of the roster has no art
		# yet (docs/goal-enemy-candidates.md), so "most rows" is who that was.
		var initial := Label.new()
		var who := String(enemy.display_name)
		initial.text = who.substr(0, 1).to_upper() if who != "" else "?"
		initial.custom_minimum_size = Vector2(PORTRAIT_SIZE, PORTRAIT_SIZE)
		initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		initial.add_theme_font_size_override("font_size", UITheme.FONT_LEAD)
		initial.add_theme_color_override("font_color", tint)
		frame.add_child(initial)
	return frame

# --- the buffs a body is carrying, UNDER ITS PICTURE (§13) ------------------
#
# The board draws a body's statuses as a strip of pips beneath it
# (BattlefieldView's status strip), and this list drew them nowhere: a buffed
# enemy's row differed from an unbuffed one only in the red clause hanging off it,
# and a clause is only ever added by a status the goal-facing SIDE of which does
# something. A Strength on the front-line body changes nothing about the goal and
# so said nothing here, on the one screen the player is looking at while deciding
# what to do about it.
#
# So the portrait grows a strip of its own, in the same place and the same order
# the board puts it, and pairing a row with its body stays the glance it became
# when the portraits arrived.
#
# SMALL, AND IT WRAPS WIDE RATHER THAN TALL. These are 12px against the portrait's
# 26 — the board's pips are the readable copy and these are the reminder that there
# ARE some.
#
# The strip is THREE CHIPS WIDE, not one portrait wide, and that is the whole
# geometry decision. Capped to the portrait's own 26px it fits one chip per line,
# so a body carrying three of them stood a 26px picture on top of three stacked
# rows and made its checklist line half as tall again as the two lines of goal text
# beside it. HEIGHT is the scarce thing on this page (the left column measures 590
# of the 625 a 720p window leaves), width is not: three across costs the wrapped
# text 26px and keeps the common case — one, two or three buffs — to a single line
# under the picture, with six fitting in two.
#
# Past BUFF_STRIP_MAX the overflow is a "+N" chip rather than more rows: the exact
# count of a long tail is a question for the body's hover.
const BUFF_ICON_SIZE := 12
const BUFF_STRIP_MAX := 6
const BUFF_STRIP_W := 52

func _buff_strip(entry: Dictionary) -> Control:
	var rows: Array = GameLoop2.enemy_statuses(entry)
	if rows.is_empty():
		return null
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", UITheme.GAP_HAIR)
	flow.add_theme_constant_override("v_separation", UITheme.GAP_HAIR)
	flow.custom_minimum_size = Vector2(BUFF_STRIP_W, 0)
	flow.alignment = FlowContainer.ALIGNMENT_CENTER
	# Marked so the page's fit and portrait-counting walks can tell these chips
	# apart from the row's own picture — both checklists count bodies by walking for
	# TextureRects, and a buff pip is not a body (see test_overworld2's
	# _texture_rects_under, which reads the same meta the character icon carries).
	flow.set_meta(&"buff_strip", true)
	var shown: int = mini(rows.size(), BUFF_STRIP_MAX)
	for i in range(shown):
		var row: Dictionary = rows[i]
		var sd: StatusData = row["status"]
		if sd == null or sd.image == null:
			continue
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel",
			UITheme.flat(UITheme.BG, 3, 1, 1, UITheme.GOLD.lerp(UITheme.BORDER, 0.35)))
		chip.add_child(UITheme.timed_art(Cosmetics.status_art(sd), BUFF_ICON_SIZE,
			int(row.get("games", 0)) > 0))
		HoverCard.attach(chip, _status_card(sd, StatusData.ENEMY, int(row["stacks"]),
			false, int(row.get("games", 0)), GameLoop2.answered_any_time(entry)))
		flow.add_child(chip)
	if rows.size() > shown:
		var more := UITheme.chip("+%d" % (rows.size() - shown), UITheme.TEXT_DIM, UITheme.FONT_MICRO)
		more.tooltip_text = "%d more on this body — hover it on the board for the lot." \
			% (rows.size() - shown)
		flow.add_child(more)
	return null if flow.get_child_count() == 0 else flow

# The same portrait for the LEVEL-UP row, because the same reasoning applies to
# it. Every other row on this list leads with a picture of whose goal it is — the
# enemy's face on a Cleared row, the status symbol on a status row — and the
# level-up row led with nothing, even though it is the one row on the list that
# belongs to the player rather than to something on the board. It read as a loose
# clause floating above the enemies, when it is the character's standing challenge
# and the character is exactly as identifiable by their face as an enemy is.
#
# The ICON rather than the full portrait — the full figure lives at the head of
# the board, where it has the room — and at STATUS_ICON_SIZE rather than at an
# enemy's PORTRAIT_SIZE. It is the size of the status marks it shares these lists
# with, which is the right company for it: a status and a level-up condition are
# both standing clauses ON THE PLAYER, where an enemy portrait is a body on the
# board. It also costs the page four fewer pixels than an enemy's would, and the
# overworld's left column has thirteen to give (test_overworld2's _assert_fits).
func _character_icon_rect(character: CharacterData, tint: Color = UITheme.GOLD) -> Control:
	if character == null:
		return null
	var tex: Texture2D = character.shown_icon()
	if tex == null:
		return null
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel",
		UITheme.flat(UITheme.BG, 4, 2, 1, tint.lerp(UITheme.BORDER, 0.45)))
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.tooltip_text = ("%s, your character: their challenge for the run." if character.id == GameState.character_id
		else "%s, from a Mysterious Mask: their challenge stands beside yours.") % character.display_name
	# Marked, so "how many BODIES are on this list" stays an answerable question.
	# Both checklists count their portraits by walking for TextureRects, and the
	# player's face is not one of the board's — see test_overworld2's
	# _texture_rects_under.
	frame.set_meta(&"character_portrait", true)
	frame.add_child(UITheme.crisp_tex(tex, STATUS_ICON_SIZE))
	return frame

# One checklist row: a bordered CheckBox tinted `color`; `emphasise` gives the
# main-goal row a heavier border so it reads as the primary question. Kept to a
# single tight line each — the stage above it is the board, and the checklist has
# to stay a glanceable list rather than a stack of cards.
# One checklist line. When `enemy` is given the row leads with that body's
# portrait; the write-up of how it was beaten AT this game is asked for by the
# tick's own confirm (_arm_row) rather than by a button on the line.
# `mark` is a chip the row leads with instead of a word — today the status symbol
# (_status_mark), handed in built rather than as a texture because what it carries
# (its frame, its hover card) is the caller's fact, not the row's.
# A COUNTED GOAL'S CONTROLS, in place of the row's tick box (§7.7).
#
# "Defeat 3 bugs" is one goal answered three times, so the row is a tally rather
# than a promise: `−  2 / 3  +` and the goal beside it. The box is still there —
# every accessor on this class is written in terms of it, and it is what carries
# the row's green wash, its lock and its claim — but it is HIDDEN and driven by
# the counter, because a box you could tick directly would be a way to answer
# three bugs with one press.
#
# `counter` is {at, target, on_plus, on_minus}; empty for the 127 goals that are
# a plain tick box, which is every caller but the counted branch of
# populate_play_panel.
const COUNT_BTN := 26
# …and HALF-HEIGHT, so the stacked pair (2 × 19 + a hair) is no taller than the
# portrait-and-box line every other row is. At 26 each the counted row stood 14px
# taller than its neighbours and read as a different kind of goal.
const COUNT_BTN_H := 19

func _counter_controls(counter: Dictionary, color: Color, locked: bool) -> Control:
	var at: int = int(counter.get("at", 0))
	var target: int = maxi(1, int(counter.get("target", 1)))
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	# THE TWO BUTTONS STACK, `+` OVER `−`, TO THE LEFT OF THE TALLY.
	#
	# Side by side they were two same-sized targets in a row with the number
	# between or beside them, and "which one is up" had to be read rather than
	# aimed at. Stacked, the pair is a spinner: up is up, down is down, and the
	# count they drive sits beside them being the thing that changes. It also
	# halves the horizontal room the control takes in the narrowest column on the
	# page, which is what buys the tally its own space.
	#
	# `−` IS THERE FROM THE START, DARKENED AND DISABLED AT 0. It used to appear
	# only once there was something to take back, which made the row change shape
	# under the mouse on its first press; now the pair is always a pair, and the
	# `−` just lights up when it has something to do.
	var spin := VBoxContainer.new()
	spin.add_theme_constant_override("separation", UITheme.GAP_HAIR)
	spin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not locked:
		spin.add_child(_count_button("+", UITheme.GOLD,
			"One more — the press that reaches %d resolves the goal." % target,
			counter.get("on_plus", Callable())))
	# A counter is the one answer on this list that can be walked back
	# (GameLoop2.retreat_goal): it has spent nothing yet, and a stray press on a
	# row you are going to press three times is a misclick rather than a decision.
	if not locked:
		var minus: Button = _count_button("−", UITheme.TEXT_DIM,
			"Take one back — nothing has been spent yet.",
			counter.get("on_minus", Callable()))
		if at <= 0:
			minus.disabled = true
			minus.tooltip_text = "Nothing to take back yet."
		spin.add_child(minus)
	if spin.get_child_count() > 0:
		line.add_child(spin)
	else:
		# A LOCKED counter has no buttons, and the column built for them was dropped
		# unfreed: an orphan per locked counter row per repaint of the checklist (the
		# play bot's empty boxes, 4 Dec 2026).
		spin.free()

	var tally := Label.new()
	tally.text = "%d / %d" % [at, target]
	tally.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	# THE TARGET IS ON THE ROW, not only in the goal's wording. "Defeat 3 bugs"
	# says how many; what it cannot say is how many you have already reported, and
	# that is the number the player is actually keeping in their head.
	tally.add_theme_color_override("font_color",
		UITheme.SUCCESS if at >= target else color)
	tally.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tally.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tally.custom_minimum_size = Vector2(44, 0)
	line.add_child(tally)
	return line

func _count_button(glyph: String, tint: Color, tip: String, on_press: Callable) -> Button:
	var b := HoverButton.new()
	b.text = glyph
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(COUNT_BTN, COUNT_BTN_H)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	b.add_theme_color_override("font_color", tint)
	b.add_theme_color_override("font_hover_color", UITheme.TEXT)
	for state in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(state, UITheme.flat(
			tint.lerp(UITheme.BG, 0.78 if state == "hover" else 0.90),
			4, 0, 1, tint.lerp(UITheme.BORDER, 0.35)))
	# DISABLED READS AS DARKENED: the `−` at zero is there to hold its place.
	b.add_theme_stylebox_override("disabled", UITheme.flat(
		UITheme.BG.lerp(Color.BLACK, 0.25), 4, 0, 1, UITheme.BORDER.lerp(UITheme.BG, 0.5)))
	b.add_theme_color_override("font_disabled_color", UITheme.TEXT_FAINT.lerp(UITheme.BG, 0.4))
	if on_press.is_valid():
		b.pressed.connect(on_press)
	return b

func verify_row(text: String, color: Color, emphasise: bool,
		enemy: GoalEnemyData = null, character: CharacterData = null,
		instance: int = 0, mark: Control = null,
		counter: Dictionary = {}, bind: bool = true) -> Dictionary:
	text = text.strip_edges()
	var wrap := PanelContainer.new()
	# QUIET AT REST, LOUD WHEN IT MATTERS (the owner, 18 Nov 2026). Every row used
	# to be gold text in a gold frame, so a list of six read as one gold block and
	# the hover that points a row at its body changed almost nothing. A row now
	# rests in parchment on a plain hairline, and the row's own colour is spent on
	# the three moments that are news: its portrait rim, the hover, and a warning.
	# A DANGER row (a status demanding something) keeps its red at rest — that one
	# IS news before anyone hovers it.
	var warns: bool = color == UITheme.DANGER
	var text_color: Color = color if warns else UITheme.TEXT
	var border: Color = color.lerp(UITheme.BORDER, 0.35) if (warns or emphasise) \
		else UITheme.BORDER
	var width: int = 2 if emphasise else 1
	var idle: StyleBox = UITheme.flat(Color(UITheme.BG, 0.6), 5, 4, width, border)
	# The WHOLE ROW answers, not just the box: a ticked row goes green-washed and
	# green-rimmed, so a filled checklist reads at a glance from the board beside
	# it rather than needing each little box squinted at in turn.
	var ticked_box: StyleBox = UITheme.flat(UITheme.SUCCESS.lerp(UITheme.BG, 0.80), 5, 4,
		maxi(width, 2), UITheme.SUCCESS.lerp(UITheme.BORDER, 0.15))
	# …and a LIT row is the third state: the board beside this list is pointing at
	# the body this goal belongs to (see bind_row_to_body).
	var lit: StyleBox = UITheme.flat(color.lerp(UITheme.BG, 0.78), 5, 4,
		maxi(width, 2), color.lerp(Color.WHITE, 0.35))
	var ticked := {"on": false}
	var paint := func(is_lit: bool) -> void:
		if not is_instance_valid(wrap):
			return
		if bool(ticked["on"]):
			wrap.add_theme_stylebox_override("panel", ticked_box)
		else:
			wrap.add_theme_stylebox_override("panel", lit if is_lit else idle)
	wrap.add_theme_stylebox_override("panel", idle)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", UITheme.GAP)
	wrap.add_child(line)
	# The body's own portrait, right where its name is about to be read — or the
	# CHARACTER's, on the level-up row, which is the one row here whose owner is the
	# player. The two are mutually exclusive: `verify_row` is handed an enemy or a
	# character, never both.
	# The phase's picture when this row is about a body on the board (§7.6) — the
	# instance is what makes that lookup possible, and a row with none (an offered
	# boss on the notice, a level-up row) falls back to the sheet's own art.
	var portrait: Control = _enemy_icon_rect(enemy, color,
		GameLoop2.entry_image(GameLoop2.entry_for(instance)) if instance > 0 else null)
	if portrait != null:
		# …AND THE BUFFS IT IS CARRYING, under it (_buff_strip). A column rather than
		# a wider row: the strip is capped to the portrait's own width, so it stacks
		# under the picture exactly as the board's pips do and costs the row's text
		# nothing horizontally.
		var strip: Control = _buff_strip(GameLoop2.entry_for(instance)) if instance > 0 else null
		if strip != null:
			var col := VBoxContainer.new()
			col.add_theme_constant_override("separation", UITheme.GAP_HAIR)
			col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			# The column is as wide as the STRIP (BUFF_STRIP_W), so the picture is
			# centred over it rather than stretched to its width — a PanelContainer
			# in a VBox fills it otherwise, and a 26px portrait blown to 52 is a
			# different portrait from the ones on the rows above and below it.
			portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			col.add_child(portrait)
			col.add_child(strip)
			portrait = col
	else:
		portrait = _character_icon_rect(character, color)
	# A BODY'S MARK RIDES ON ITS PORTRAIT, not beside it. Every other row in the
	# winning-run section leads with exactly one thing — a status's symbol, the
	# character's face — so a body row carrying a portrait AND a flag as siblings
	# pushed its box ~16px right of the two above it, and three boxes that do the
	# same job stopped lining up down the column. Overlaid, the row keeps exactly
	# the width it had before the flag existed.
	if portrait != null and mark != null:
		# The picture at its OWN size, with the badge pinned inside its bottom-right
		# corner — not stretched to the slot, which blew a 26px chip up to 44 and
		# made this row's portrait bigger than every other row's.
		var inner := Control.new()
		inner.custom_minimum_size = Vector2(PORTRAIT_SIZE + 6, PORTRAIT_SIZE + 6)
		portrait.set_anchors_preset(Control.PRESET_FULL_RECT)
		inner.add_child(portrait)
		mark.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		mark.offset_left = -BADGE_SIZE
		mark.offset_top = -BADGE_SIZE
		mark.offset_right = 0
		mark.offset_bottom = 0
		inner.add_child(mark)
		# …and the whole thing centred in a fixed-width slot, which is what puts
		# this row's box under the ones above it (see LEAD_COLUMN_W).
		var slot := CenterContainer.new()
		slot.custom_minimum_size = Vector2(LEAD_COLUMN_W, 0)
		slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slot.add_child(inner)
		line.add_child(slot)
	elif portrait != null:
		line.add_child(portrait)
	elif mark != null:
		line.add_child(mark)
	# A COUNTED ROW LEADS WITH ITS TALLY (§7.7), where every other row leads with
	# its box — the counter IS this row's answer, so it sits where the answer goes.
	if not counter.is_empty():
		line.add_child(_counter_controls(counter, color,
			bool(counter.get("locked", false))))
	var cb := CheckBox.new()
	cb.text = text
	cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# A level-up clause reads "Use sorrow or self-inflicted pain as a weapon →
	# Gain +1 Small Chest and +1 Scramble", and an unwrapped CheckBox claims every
	# pixel of that as its minimum width — which is what pushed the left column to
	# 772px and put a horizontal scrollbar under the whole page. Wrapped, the row
	# is as tall as it needs and as wide as it is given.
	cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cb.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
	cb.add_theme_color_override("font_color", text_color)
	cb.add_theme_color_override("font_pressed_color", text_color)
	cb.add_theme_color_override("font_hover_color", UITheme.GOLD)
	cb.toggled.connect(func(on: bool):
		ticked["on"] = on
		paint.call(lit_instances.has(instance))
		cb.add_theme_color_override("font_color",
			UITheme.SUCCESS.lerp(Color.WHITE, 0.55) if on else text_color))
	line.add_child(cb)
	# THE BOX ON A COUNTED ROW IS STATE, NOT A CONTROL. Hidden rather than absent:
	# `_lock_row`, `_open_claim`, `_arm_row` and the green wash are all written in
	# terms of this CheckBox, and every test on this class reads it — so a counted
	# row keeps one and the counter drives it. A LABEL takes over the words, since
	# a hidden box takes its text with it.
	if not counter.is_empty():
		cb.visible = false
		var words := Label.new()
		words.text = text
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		words.add_theme_font_size_override("font_size", UITheme.FONT_TEXT)
		words.add_theme_color_override("font_color",
			UITheme.SUCCESS.lerp(Color.WHITE, 0.55)
			if bool(counter.get("locked", false)) else text_color)
		line.add_child(words)
	# NO NOTES BUTTON ON THE ROW. Every enemy row and the level-up row used to end
	# in one, which is a second control on every line of a list whose lines are
	# already a portrait, a symbol, a box and a wrapped sentence — and it was a
	# button pressed at the same moment as the box beside it, since what you have
	# to say about a kill is freshest the second you tick it. The editor is IN THE
	# CONFIRM now (_arm_goal_row): one press, both answers, and the row keeps the
	# width the button was taking.
	# Bound last: the hover covers what is IN the row, so the row has to be in it.
	# Not for a GROUP's row (`bind` false), which `instance` only lends its picture
	# and buff strip: the caller binds it to every body it stands for (_bind_group).
	if bind:
		bind_row_to_body(wrap, instance, paint)
	return {"row": wrap, "check": cb, "paint": paint}

func _verify_head(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	l.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	return l

# The HEAD OF EITHER LIST: the caption, and the way to what is already done.
#
# Both states of this panel say what is still owed and nothing about the rest of
# the run (see GameLoop2.completed_goals), so the record needs a door and this is
# where it belongs: the line the player is already reading to find out what this
# column is a list OF. The count is on the button because it is the whole reason
# to press it — "17 done" is worth opening, "0 done" answers itself.
#
# ONE ROW, not a band of its own: the left column is 612px of a 625px window
# (test_overworld2's _assert_fits) and the caption was leaving the whole width to
# the right of it empty. The button costs the checklist no height at all.
func _verify_head_row(text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP)
	var head := _verify_head(text)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(head)
	row.add_child(completed_button())
	return row

# The ✓ button itself. Public so a headless test can press it the way a player
# would, rather than calling the page's opener directly and proving nothing about
# the checklist.
func completed_button() -> Button:
	var done: int = GameLoop2.completed_goals.size()
	var btn := HoverButton.new()
	btn.text = "✓  %d done" % done
	btn.tooltip_text = ("Everything you've ticked this run, by game. The list above is "
		+ "only what's still owed.")
	btn.add_theme_font_size_override("font_size", UITheme.FONT_SMALL)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# COSTS THE COLUMN NO HEIGHT. A default Button is a good ten pixels taller than
	# the caption beside it, and the overworld's left column has three to give
	# (test_overworld2's _assert_fits, which caught exactly this at 628 of 625). A
	# 2px content margin puts it back on the caption's own line.
	for state in ["normal", "hover", "pressed", "focus"]:
		btn.add_theme_stylebox_override(state, UITheme.flat(
			CompletedGoalsPanel.DONE.lerp(UITheme.BG, 0.86 if state == "hover" else 0.94),
			4, 2, 1, CompletedGoalsPanel.DONE.lerp(UITheme.BORDER, 0.45)))
	# Quiet by default and lit once there is something in it: an empty ledger is
	# still worth a button — it is where the record LIVES, and a control that
	# appears out of nowhere on the second game is a control nobody finds.
	btn.add_theme_color_override("font_color",
		CompletedGoalsPanel.DONE.lerp(Color.WHITE, 0.35) if done > 0 else UITheme.TEXT_FAINT)
	btn.set_meta(&"completed_button", true)
	btn.pressed.connect(func() -> void:
		if _page != null and is_instance_valid(_page):
			_page.show_completed_goals())
	return btn

# A ROW ALREADY RESOLVED IS NOT A CLAIM (§2.1). Every box on this list is a
# confirm, and confirming one resolves and LOCKS it, so a pressed-and-locked row
# has already had its effect — handing it to the report would deal a second hit
# for a goal that was met once. `disabled` is the whole test: nothing on this list
# is disabled except by _lock_row, and nothing can be pressed without going
# through it.
func _open_claim(check) -> bool:
	return check != null and is_instance_valid(check) \
		and check.button_pressed and not check.disabled

# The instances the player ticked as fulfilled this game and has NOT already
# resolved. In practice this is empty — the checklist resolves everything it is
# handed the moment it is confirmed — and it stays here because "the report deals
# the hit for anything still outstanding" is the rule, not "the report never
# deals one".
func ticked_fulfilments() -> Array:
	var out: Array = []
	for f in fulfil_checks:
		if _open_claim(f["check"]):
			out.append(f["instance"])
	return out

# The ticked STATUS rows, in the shape beat_game's `claims` wants (§13): the
# player-side rows met this game (the buff goals, and the `demand` rows whose price
# is dodged by answering them), the enemy bonus objectives claimed, and the goals
# cleared the OTHER way.
#
# The `instead` ticks are a separate list all the way through — never folded into
# `ticked_fulfilments` — because the report records a defeat for every fulfilment
# it is handed, and these are exactly the clears that must leave no record.
#
# Returned even when nothing at all is ticked, unlike before: an EMPTY report is
# the answer a missed `demand` is billed for, and a caller handed {} could not tell
# "nothing was ticked" from "no checklist asked".
func ticked_status_claims() -> Dictionary:
	var goals: Array = []
	for s in status_goal_checks:
		if _open_claim(s["check"]):
			goals.append(s["status"])
	var bonuses: Array = []
	for b in bonus_checks:
		if _open_claim(b["check"]):
			bonuses.append({"instance": b["instance"], "status": b["status"]})
	var instead: Array = []
	for i in instead_checks:
		if _open_claim(i["check"]):
			instead.append({"instance": i["instance"], "status": i["status"]})
	return {"status_goals": goals, "bonuses": bonuses, "instead": instead}
