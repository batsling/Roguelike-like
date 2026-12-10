extends Control

# The games-first (2.0) "spend a piece of loot" flow, as a self-contained
# full-screen modal (§4.1 scrolls, §4.3 pills). The loot window opens one with
# start(host, loot_index, overworld); the modal owns the rest:
#   1. show the piece — its art and, when the type is UNIDENTIFIED, a masked name
#      and no Preference, because that mask is the gamble the player is taking.
#   2. on Use: LootSystem.use_loot, which consumes the entry, resolves it through
#      whichever system owns it, and fires Echo Chamber's copies of the last three
#      used. Then walk the returned `requests` (identify-which / stun-which /
#      teleport) through small pickers.
#   3. write what it did to the LOG, and SAY IT ON A SCREEN — see `_report_outcome`
#      and `_show_outcome`. What a piece did can be anything from moving you across
#      the map to nothing at all, and a log line under a board that has just changed
#      is not an answer the player can find again. The screen never identifies a
#      piece the use did not: an unidentified one that gave nothing away comes back
#      `???`.
#   4. emit `finished` and free itself so the page refreshes.
#
# IT IS ONE MODAL FOR BOTH KINDS deliberately. A pill needs fewer words than a
# scroll, but the two need the same things — a look at what you are about to
# spend, a confirm, and somewhere for a follow-up choice to be made — and the
# echo means either kind can hand back a request that belongs to the other. A
# CARD is the third kind through the same door (LootSystem.use_entry routes it to
# CardSystem.play_card), which is why playing one lost its Done screen too.
#
# Built entirely in code (no scene file), on its own CanvasLayer so it always
# centers over the overworld regardless of what opened it.

signal finished
# The piece was actually SPENT, as against the player backing out — `finished`
# fires either way, and a caller that has to know the difference (the drop modal,
# for which "used the offer" ends the drop and "cancelled" leaves it on the table)
# cannot tell from `finished` alone.
signal used

# The entry being spent: {"type": "scroll"|"pill"|"potion"|"card"|"wand", "id": …,
# "horse": …, "charges": …}.
var _entry: Dictionary = {}
# The PACK'S OWN piece this screen spends — the Dictionary in GameState.loot_items,
# not a copy — or {} for a LOOSE piece, the one a game has just paid out and taken
# on the spot instead of carried (§4.3). The difference is only whether a slot is
# emptied first; see LootSystem.use_entry.
#
# The PIECE is kept, never its slot number: a slot is only good until the pack next
# changes, and this screen waits — a throw is aimed on the board for as long as the
# player likes. A piece put down, binned or eaten before above it in the pack moved
# every index after it down one, and a kept index then spent the piece that slid
# into its place (an Identify for the aimed potion; found by the play bot, 4 Dec
# 2026). `_carried_at()` asks where the piece is NOW, and -1 means it is gone.
var _piece: Dictionary = {}
# The CanvasLayer this modal sits on. 120 clears the page; a use opened from ON TOP
# of another modal has to clear that one too, and the drop modal is 122 — so the
# caller that opened it says how high to go rather than this screen guessing.
var layer_index: int = 120
var _requests: Array = []
# What the use turned out to have done — filled in by `_on_read` and read by
# `_report_outcome`, which only needs to know whether it was EMPTY: every line in
# here has already gone to the log by then, and silence is the one case that
# still needs saying.
var _outcome_logs: Array = []
# The piece was a gamble and is not one any more: this use is what identified it.
var _newly_learned: bool = false
# What Echo Chamber replayed on top of this use, by name. The relic's copies land
# in the same merged `logs` as the piece's own, so without this the log is four
# pieces' worth of effects and no account of where three of them came from.
var _echoed: Array = []
var _panel: PanelContainer = null
var _body: VBoxContainer = null
var _scroll: ScrollContainer = null
# The body's width, and the most of its height shown before it scrolls.
const BODY_W := 404.0
const BODY_MAX_H := 420.0
var _layer: CanvasLayer = null
var _overworld: Node = null
var _rng := RandomNumberGenerator.new()

const ACCENT := Color(0.61, 0.35, 0.71)

func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# So a death this use causes can find the screen and wait for it
	# (Overworld2._hold_death, LOOT_USE_MODAL_GROUP).
	add_to_group(&"loot_use_modal")
	# Seeded out of the global stream rather than off the clock, for the reason
	# RewardScreen is: a modal built per use should be repeatable within a seeded
	# run (see GameState.reset_run).
	_rng.seed = randi()

# Entry point for a CARRIED piece. `overworld` is the Overworld2 scene (for
# teleport fulfilment).
func start(host: Node, loot_index: int, overworld: Node) -> void:
	_mount(host)
	if loot_index < 0 or loot_index >= GameState.loot_items.size():
		_finish()
		return
	# NORMALITY (docs/loot-passives.md §18): the action limit is reached, so this
	# screen does not open — said in a toast, nothing spent.
	if GameState.refuse_action():
		_finish()
		return
	var entry = GameState.loot_items[loot_index]
	if not (entry is Dictionary) or not entry.has("id"):
		_finish()
		return
	_overworld = overworld
	_entry = (entry as Dictionary).duplicate(true)
	# A BLUEPRINT COPYING A PIECE YOU USE is used AS that piece (docs/loot-passives.md
	# §2): the screen shows, aims and resolves the copy, and LootSystem.use_loot
	# spends the Blueprint for it.
	var copied: Dictionary = LootPassives.usable_copy(loot_index)
	if not copied.is_empty():
		_entry = copied
	_piece = entry
	# A PASSIVE PIECE THAT CAN EVOLVE (a Garlic trinket, docs/loot-passives.md §13)
	# has nothing to spend, so its screen IS the evolve screen.
	if copied.is_empty() and not LootSystem.is_weapon(entry) and LootPassives.is_passive(entry) \
			and not WeaponSystem.evolutions_ready(entry).is_empty():
		show_evolve()
		return
	_show_intro()

# Entry point for a LOOSE piece — one that is not in the pack, which is the drop
# modal's offer taken on the spot rather than carried. Nothing is removed from the
# pack when it fires; everything else about spending it is identical, which is why
# both paths land in the same screen.
func start_entry(host: Node, entry: Dictionary, overworld: Node) -> void:
	_mount(host)
	if entry.is_empty() or not entry.has("id"):
		_finish()
		return
	if GameState.refuse_action():
		_finish()
		return
	_overworld = overworld
	_entry = entry.duplicate(true)
	_piece = {}
	_show_intro()

# A piece from the pack, rather than one taken where it dropped.
func _carried() -> bool:
	return not _piece.is_empty()

# Where the piece this screen spends sits in the pack NOW: its index, or -1 for a
# loose piece AND for a carried one that has left the pack since the screen opened.
# Every read of the slot goes through here; see `_piece`.
func carried_index() -> int:
	return GameState.loot_index_of(_piece) if _carried() else -1

func _mount(host: Node) -> void:
	_layer = CanvasLayer.new()
	_layer.layer = layer_index
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(_layer)
	_layer.add_child(self)

func _is_pill() -> bool:
	return String(_entry.get("type", "")) == "pill"

# Which verb this use is buying. A potion is the only piece with two, and the
# answer is the button the player pressed rather than anything about the piece —
# it rides into LootSystem as `ctx.verb` and decides which half of the sheet row
# resolves (potions-design.md §4).
var _verb: String = "quaff"
# Where a throw landed, once the board picker has answered. Carried on the modal
# because the SAME cell has to reach the echoes: an echoed potion re-throws at the
# square the original was aimed at (§4.2).
var _target = null

# ---------------------------------------------------------------------------
# Intro screen — show the scroll and offer Read.
# ---------------------------------------------------------------------------

func _show_intro() -> void:
	_rebuild_panel()
	var identified: bool = LootSystem.is_identified(_entry)
	# At the dose's OWN size (§4.3): a horse capsule is drawn oversized here as it is
	# everywhere else, because it is the one fact about a dose the player can always
	# read off the picture. This used to be a fixed 96px box, which normalised the
	# two doses to the same size on the very screen that asks you to commit to one.
	var art: TextureRect = LootSystem.art_tex(_entry, 96)
	art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_body.add_child(art)
	_body.add_child(_heading("%s %s" % [LootSystem.glyph(_entry), LootSystem.display_name(_entry)],
		ACCENT, 22))
	var summary: String = LootSystem.description(_entry)
	if identified:
		# THE PREFERENCE AS A CHIP, in its own colour. This is the fact the whole
		# decision turns on and it was a line of grey body text — the same weight as
		# the sentence under it, on a screen whose only question is "do you want this
		# to happen to you".
		var chips: Array = [UITheme.chip(LootSystem.kind_name(_entry), LootSystem.LOOT_COLOR)]
		# A CARD HAS NO PREFERENCE and never had (docs/cards-design.md §2), so the
		# second chip is conditional now. It used to be unconditional because every
		# identified piece had one; an empty chip is a coloured blank next to the
		# kind, which reads as a fact the screen forgot to fill in.
		var pref: String = LootSystem.preference(_entry)
		if pref != "":
			chips.append(UITheme.chip(pref, UITheme.preference_color(pref)))
		_body.add_child(_chip_row(chips))
		# Live Stun / Shield numbers, coloured when they moved (LiveNumbers).
		_body.add_child(LiveNumbers.body(LootSystem.description(_entry, true, true),
			Color(0.75, 0.75, 0.8), 0, HORIZONTAL_ALIGNMENT_CENTER))
		# The KEYWORD STRIP (§17), on the same terms an item card carries one: what
		# a Scroll of Fire does is written in the names of three mechanics, and the
		# reader is about to spend it on the strength of that sentence. Only on an
		# IDENTIFIED piece — an unidentified one deliberately says nothing about what
		# it does, and a strip naming Burn and Fire under "this is a gamble" would
		# give the whole thing away.
		Keywords.attach(_body, summary)
	else:
		_body.add_child(_chip_row([
			UITheme.chip(LootSystem.kind_name(_entry), LootSystem.LOOT_COLOR),
			UITheme.chip("Unidentified", UITheme.TEXT_DIM),
		]))
		# ??? AND NOTHING ELSE (LootSystem.UNKNOWN_TEXT). Each kind used to write its
		# own paragraph here — that the Preference could be anything, that using it
		# is how you find out, and for a wand that the charge count is part of the bet
		# too. All of it is already said by the screen around it: the Unidentified
		# chip beside the kind, the Preference chip that is missing, the button that
		# spends it. The blank is the fact.
		_body.add_child(_muted(LootSystem.UNKNOWN_TEXT))
	if _echo_note() != "":
		_body.add_child(_muted(_echo_note()))
	# ONE ROW, TWO WEIGHTS. The confirm and the way out used to be two stacked
	# default-grey buttons, which is the same screen furniture saying the two answers
	# are equally likely — on the relic drop sitting right behind this one in the
	# queue, the take is green and 190px wide. Same question, same shape now.
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	var cancel := UITheme.quiet_button("Cancel", Vector2(120, 38))
	cancel.pressed.connect(_finish)
	actions.add_child(cancel)
	# TWO VERBS ON A POTION, side by side (§4.5). Quaff is the confirm — it is the
	# one that happens right here, on this screen — and Throw sits beside it as its
	# own weight, because the choice between them is the whole of what the kind is
	# for and a "more options" arrangement would make one of them the default.
	#
	# The Throw button is offered on any UNKNOWN bottle and hidden only on a KNOWN
	# one with nothing on its tile side, which is Raise Level and nothing else:
	# hiding it for unknowns would leak which bottles have no throw.
	# A WAND THAT MUST BE AIMED ARMS THE PICKER RATHER THAN RESOLVING (§4.2). It is
	# the same button and the same word — Zap — because from the player's side it is
	# the same act; what changes is that the board asks where before anything is
	# spent. Nothing comes off the charge count until the square is clicked, so
	# backing out of the picker costs nothing, exactly as cancelling a throw does.
	var aiming: bool = LootSystem.must_aim(_entry)
	var read_btn := UITheme.confirm_button(
		"%s →" % LootSystem.use_verb(_entry), Vector2(170, 38), 15)
	read_btn.pressed.connect(_arm_aim if aiming else _on_read)
	# A WEAPON SWINGS ONLY WHEN FULL (docs/loot-passives.md §12). The button stays,
	# disabled and saying how far off it is, so the screen still says what it does.
	if LootSystem.is_weapon(_entry) and not WeaponSystem.is_ready(_entry):
		read_btn.disabled = true
		read_btn.text = "Swing (%d / %d)" % [WeaponSystem.charges_of(_entry),
			WeaponSystem.max_charges(_entry)]
		read_btn.tooltip_text = "Complete its goal in a game for +1 Charge."
	actions.add_child(read_btn)
	# EVOLVE (docs/loot-passives.md §13): offered whenever the run holds what one of
	# this weapon's evolutions asks for, full or not.
	if carried_index() >= 0 and not WeaponSystem.evolutions_ready(_piece).is_empty():
		var evo_btn := UITheme.action_button("Evolve →", UITheme.GOLD, Vector2(150, 38), 15)
		evo_btn.name = "EvolveButton"
		evo_btn.pressed.connect(show_evolve)
		actions.add_child(evo_btn)
	if LootSystem.can_throw(_entry):
		# IN THE BOTTLE'S OWN VIOLET, not a second green. Both are affirmatives and
		# two identical plates would read as one button drawn twice — the point of
		# the pair is that they are different answers to the same question.
		var throw_btn := UITheme.action_button("Throw →", PotionSystem.POTION_COLOR,
			Vector2(150, 38), 15)
		throw_btn.pressed.connect(_arm_throw)
		actions.add_child(throw_btn)
	_body.add_child(actions)
	read_btn.grab_focus()

# What Echo Chamber is about to add, named rather than left as a surprise: the
# relic changes what SPENDING one piece of loot means, and a player who cannot see
# the three copies coming cannot plan around them (§4.3).
func _echo_note() -> String:
	# A zap fires the copies like any other use (docs/loot-passives.md §9), so a
	# wand gets the note too.
	if GameState.loot_echo_depth() <= 0:
		return ""
	var names: Array = _echo_names()
	if names.is_empty():
		return "Echo Chamber: nothing used yet for it to copy."
	return "Echo Chamber will also use: %s." % ", ".join(PackedStringArray(names))

# The pieces Echo Chamber is about to replay, newest first. Read BEFORE the use —
# `LootSystem` pushes this use onto the same memory as it resolves, so asking
# afterwards gets an answer that includes the piece you just spent.
func _echo_names() -> Array:
	var depth: int = GameState.loot_echo_depth()
	var memory: Array = LootSystem.used_memory()
	if depth <= 0 or memory.is_empty():
		return []
	var names: Array = []
	for i in range(memory.size() - 1, maxi(0, memory.size() - depth) - 1, -1):
		names.append(LootSystem.display_name(memory[i]))
	return names

func _on_read() -> void:
	# Through LootSystem rather than straight into ScrollSystem: consuming the
	# entry, Echo Chamber's replay of the last three pieces used, and the memory
	# this use joins are all things that happen AROUND a use and belong to neither
	# consumable system (§4.3). What comes back is the merged result — this scroll's
	# logs and requests plus every echo's — so a teleport fired twice is fulfilled
	# twice rather than silently once.
	#
	# A LOOSE piece (`_carried()` false) goes through `use_entry` instead, which is
	# the same thing minus the slot there was never anything in.
	#
	# READ BEFORE, NOT AFTER. Whether this use is what taught the player the piece
	# is a fact about the moment before it resolved — and taking a pill is precisely
	# the thing that changes it.
	var known_before: bool = LootSystem.is_identified(_entry)
	# The slot is asked for NOW, not remembered from when the screen opened (see
	# `_piece`). A carried piece that has left the pack in the meantime is not
	# spent — and neither is whatever slid into its place.
	var at: int = carried_index()
	if _carried() and at < 0:
		_gone()
		return
	# Same reason: the use joins the echo memory as it resolves, so what the echoes
	# WERE can only be read from in front of it.
	_echoed = _echo_names()
	var ctx: Dictionary = {"rng": _rng, "verb": _verb}
	if _target is Vector2i:
		# The square the player picked, carried into the resolution AND into every
		# echo of it — the copies land where the original did, because the player
		# aimed once (§4.2).
		ctx["target"] = _target
	var result: Dictionary = LootSystem.use_entry(_entry, ctx) if not _carried() \
		else LootSystem.use_loot(at, ctx)
	# A WAND'S COUNT COMES BACK ON THE RESULT (docs/wands-design.md §4.1). `_entry`
	# is this screen's own copy, and on the pack path it is the copy made BEFORE the
	# charge came off — so reading it here would print the count as it stood a moment
	# ago. Folded back in so everything downstream (the outcome screen, the log)
	# reads one number.
	if result.has("charges_left"):
		_entry["charges"] = int(result["charges_left"])
	used.emit()
	if LootSystem.is_wand(_entry) and _target is Vector2i:
		GameLog.add("You zap %s at column %d, row %d." % [
			LootSystem.display_name(_entry),
			(_target as Vector2i).x, (_target as Vector2i).y + 1], ACCENT)
	elif _verb == "throw":
		GameLog.add("You throw %s at column %d, row %d." % [
			LootSystem.display_name(_entry),
			(_target as Vector2i).x, (_target as Vector2i).y + 1], ACCENT)
	elif not _carried():
		GameLog.add("Used %s where you stood, without carrying it."
			% LootSystem.display_name(_entry), ACCENT)
	for line in result.get("logs", []):
		GameLog.add(String(line), ACCENT)
	_outcome_logs = result.get("logs", [])
	_newly_learned = not known_before and LootSystem.is_identified(_entry)
	_requests = result.get("requests", [])
	_process_next_request()

# ---------------------------------------------------------------------------
# The throw — aim first, then resolve (potions-design.md §4.2)
# ---------------------------------------------------------------------------

# Arm the board's cell picker and get out of the way. NOTHING IS SPENT HERE: the
# piece is still in the pack while the player is aiming, so cancelling the picker
# costs them nothing and this screen comes back exactly as they left it.
#
# THE MODAL HIDES RATHER THAN CLOSING. It is holding the piece, the echo
# names and the Health this use will be reported against, and all three are facts
# about the moment before the bottle resolved — a screen rebuilt after the click
# would have to go and find them again.
#
# AND IT DOES NOT ASK (decision #27). Arming the picker and clicking a square are
# two deliberate acts; a confirmation between them would sit in front of the
# fastest board verb in the game. Throwing an identified Fruit Juice at a boss is
# a mistake the run log will describe, not one the UI will prevent.
func _arm_throw() -> void:
	if _overworld == null or not _overworld.has_method("begin_loot_throw") \
			or not _overworld.begin_loot_throw(self, _entry, _piece):
		# Nowhere to throw it from — no board, or another screen owning the one
		# the picker would go on. NOTHING IS SPENT, because a throw that never
		# left your hand is not a throw, and the player is put back in front of
		# the same choice rather than being handed a broken button.
		#
		# Unless the piece has left the pack since this screen opened: then there
		# is no choice to come back to, and it says so (as throw_cancelled does).
		if _carried() and carried_index() < 0:
			_gone()
			return
		Notifications.notify("There is nowhere to throw it from right now.",
			UITheme.TEXT_DIM)
		return
	_verb = "throw"
	visible = false

# A WAND'S AIM, which is the throw's picker with a different word on it
# (docs/wands-design.md §4.2). It is a separate entry point rather than a flag on
# `_arm_throw` because the two are different acts wearing the same machinery: a
# throw is one of a potion's TWO verbs and the player chose it, and an aim is the
# only way a ray-shaped wand can be fired at all. Setting `_verb` here would be
# wrong for exactly that reason — a wand has one verb, and it is Zap.
#
# Nothing is spent: the charge comes off in LootSystem when the square is clicked,
# so backing out of the picker leaves the stick exactly as full as it was.
func _arm_aim() -> void:
	if _overworld == null or not _overworld.has_method("begin_loot_throw") \
			or not _overworld.begin_loot_throw(self, _entry, _piece):
		if _carried() and carried_index() < 0:
			_gone()
			return
		Notifications.notify("There is nowhere to point it right now.",
			UITheme.TEXT_DIM)
		return
	visible = false

# The board answered with a square. Come back and resolve, which from here on is
# the ordinary spend path — the only difference is the two keys in `ctx`.
func resolve_throw(cell: Vector2i) -> void:
	_target = cell
	visible = true
	_on_read()

# The picker was put away without landing. The piece is still in the pack — a
# bottle unthrown, a wand unfired — so the screen comes back to the same choice it
# offered before.
# Another use took over while this one was still being aimed
# (Overworld2.put_away_pending_use). Nothing was spent, and the player has moved
# on, so the screen goes rather than coming back.
func put_away() -> void:
	_finish()

# The run this screen was opened in is over (Overworld2._dismiss_uses). Taken
# down WITHOUT _finish, so nothing hears `finished`: on a lost run the answer to
# it is the verdict opening again (_on_fatal_use_closed). Nothing is spent. Out
# of the group at once, so a death check this frame cannot wait on it, and the
# arrival a teleport owed is released by _exit_tree, as any teardown does.
func dismiss() -> void:
	remove_from_group(&"loot_use_modal")
	if _layer != null and is_instance_valid(_layer):
		_layer.queue_free()
	else:
		queue_free()

func throw_cancelled() -> void:
	_verb = "quaff"
	_target = null
	visible = true
	# Put away BECAUSE the piece left the pack (BattlefieldView._check_aim): there
	# is no choice to come back to.
	if _carried() and carried_index() < 0:
		_gone()
		return
	_show_intro()

# The piece this screen was opened on has left the pack — put down, binned,
# eaten, destroyed — while the screen waited. Nothing is spent, and it says so,
# rather than spending whatever took the piece's slot.
func _gone() -> void:
	Notifications.notify("%s is no longer in your pack." % LootSystem.display_name(_entry),
		UITheme.TEXT_DIM)
	_finish()

# ---------------------------------------------------------------------------
# Requests — interactive follow-ups returned by the use (and by its echoes)
# ---------------------------------------------------------------------------

func _process_next_request() -> void:
	if _requests.is_empty():
		# The pickers come FIRST and the report last, because a request is part of
		# what the piece did: a Scroll of Identify has nothing to report until you have
		# chosen, and a Telepill has moved you by the time it does.
		_report_outcome()
		return
	var req: Dictionary = _requests.pop_front()
	match String(req.get("kind", "")):
		"identify_loot":
			_pick_identify(req)
		"remove_curse":
			_pick_remove_curse(req)
		"stun_enemies":
			_pick_stun(req)
		"teleport":
			_do_teleport(req)
		"card_teleport":
			_do_card_teleport(req)
		"copy_item":
			_pick_copy_item(req)
		"obtain_item":
			_do_obtain_item(req)
		"destroy_loot":
			_pick_destroy(req)
		"charge_loot":
			_pick_charge(req)
		"exhume":
			_pick_exhume(req)
		"offer_loot":
			# A card's "gain" that waited for its pickers (CardSystem._gain_loot).
			# Alchemize rolled (and identified) its pieces already and hands them over.
			if req.has("entries"):
				GameState.offer_loot_entries(req["entries"])
			else:
				GameState.offer_loot(String(req.get("loot_kind", "loot")), int(req.get("count", 1)))
			_process_next_request()
		_:
			_process_next_request()

# --- Identify which carried piece (choose up to N) -------------------------
#
# The candidates are entries now rather than scroll ids, because Identify covers
# every alphabet in the pack (§10). The rows are keyed by "type/id" — a pill and a
# scroll could otherwise collide on a bare id, and the whole point of the widening
# is that both are in the same list.
#
# IT IS THE PACK, NOT A LIST OF NAMES. This picker used to be a column of text
# buttons — "◆ Unidentified Pill", four times over — which is the one question in
# the game a list of names cannot answer: every unknown capsule is called the same
# thing, and what tells them apart is the COLOUR, which the player has been looking
# at in the loot window all run. So the rows are cells now, drawn the way the pack
# draws them (the art at LootSlot.ART in a band of LootSlot.ART_BAND, the name
# under it, three to a row), and picking one is picking the picture you recognise.
func _pick_identify(req: Dictionary) -> void:
	var candidates: Array = req.get("candidates", [])
	var max_pick: int = int(req.get("count", 1))
	# By KIND: the candidates are one per type/id, and every copy of an unknown
	# capsule in the pack is that capsule, so clicking any of them answers.
	if _pick_in_pack({"candidates": candidates, "count": max_pick, "exact": false,
			"by_kind": true, "verb": "identify"}, func(chosen: Array):
				_report(ScrollSystem.identify_loot_chosen(chosen))
				_process_next_request()):
		return
	var selected: Dictionary = {}   # "type/id" -> entry
	_rebuild_panel()
	_body.add_child(_heading("Identify Loot", ACCENT, 20))
	_body.add_child(_muted("Choose up to %d to identify." % max_pick))
	var grid := GridContainer.new()
	grid.columns = LootGrid.COLS
	grid.add_theme_constant_override("h_separation", UITheme.GAP_SNUG)
	grid.add_theme_constant_override("v_separation", UITheme.GAP_SNUG)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for entry in candidates:
		if not (entry is Dictionary):
			continue
		var key: String = "%s/%s" % [entry.get("type", ""), entry.get("id", "")]
		var btn := _pick_cell(entry)
		btn.toggled.connect(func(on): _toggle_select(selected, key, on, max_pick, btn, entry))
		grid.add_child(btn)
	_body.add_child(grid)
	var confirm := UITheme.confirm_button("Identify Selected", Vector2(180, 34))
	confirm.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	confirm.pressed.connect(func():
		_report(ScrollSystem.identify_loot_chosen(selected.values()))
		_process_next_request())
	_body.add_child(confirm)

# One cell of that grid: a toggle button the size of a pack slot, with the piece's
# own art and name drawn inside it.
#
# A BUTTON WITH CHILDREN, deliberately. A Button imposes no layout on what is put
# inside it, so the column of art and name is anchored over its whole rect and set
# to ignore the mouse — which leaves the press, the toggle and the theme's pressed
# state to the Button, and means selection looks the way selection looks everywhere
# else on this screen rather than being a border this file paints itself.
func _pick_cell(entry: Dictionary) -> Button:
	var btn := Button.new()
	btn.toggle_mode = true
	btn.custom_minimum_size = Vector2(LootSlot.CELL_W,
		LootSlot.ART_BAND + LootSlot.NAME_H + LootSlot.GAP * 2)
	# The pack's own hover, so a cell here says what the same cell says in the loot
	# window. A plain Button defines no `_make_custom_tooltip`, so what actually
	# appears is `attach`'s fallback string — the name and the first fact, which for
	# an unidentified piece is the name and `???`, and that is the whole truth
	# available about it.
	HoverCard.attach(btn, LootSystem.hover_card(entry))

	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.add_theme_constant_override("separation", LootSlot.GAP)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(col)

	# The same fixed band the pack uses, so a horse dose draws oversized here too
	# rather than being shrunk to match the capsule beside it (§4.3).
	var band := Control.new()
	band.custom_minimum_size = Vector2(0, LootSlot.ART_BAND)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_child(centre)
	var art: TextureRect = LootSystem.art_tex(entry, LootSlot.ART)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.add_child(art)
	col.add_child(band)

	var name := Label.new()
	name.text = LootSystem.display_name(entry)
	name.add_theme_font_size_override("font_size", UITheme.FONT_TINY)
	name.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name.custom_minimum_size = Vector2(0, LootSlot.NAME_H)
	name.max_lines_visible = 2
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(name)
	return btn

# --- Choosing in the pack itself (OwnedPick.gd) ------------------------------
#
# The pickers below that ask for something the player OWNS — a piece to identify,
# destroy or charge, a relic to copy — are answered in the pack and the relic strip
# rather than in this screen (the owner, 18 Oct 2026): this screen gets out of the
# way as it does for a throw, the pieces that can be chosen light up where they
# already sit, and the click that completes the count brings it back with the
# answer. False when the page cannot host that (no overworld, the drop screen up,
# a candidate out of reach), and the picker draws its own grid as it always did.
func _pick_in_pack(cfg: Dictionary, on_done: Callable) -> bool:
	if _overworld == null or not _overworld.has_method("begin_owned_pick"):
		return false
	if not cfg.has("accent"):
		cfg["accent"] = ACCENT
	var ok: bool = _overworld.begin_owned_pick(cfg, func(chosen: Array):
		if not is_instance_valid(self):
			return
		visible = true
		on_done.call(chosen))
	if ok:
		visible = false
	return ok

# --- Lift which curse (choose up to N) -------------------------------------
#
# The rows are the CURSE CARDS in the pack that can be lifted (docs/loot-passives.md
# §18 — Curse of the Bell cannot, so it is not offered), then the cursed weapons.
# Each curse is listed by its name and what it does in the pack.
func _pick_remove_curse(req: Dictionary) -> void:
	var max_pick: int = int(req.get("count", 1))
	_rebuild_panel()
	_body.add_child(_heading("Remove a Curse", ACCENT, 20))
	var curses: Array = ScrollSystem.removable_curses()
	var weapons: Array = ScrollSystem.cursed_weapons()
	if curses.is_empty() and weapons.is_empty():
		_body.add_child(_muted("Nothing is weighing on you."))
		_report("Nothing is weighing on you.")
		_body.add_child(_continue_button())
		return
	_body.add_child(_muted("Choose up to %d to lift." % max_pick))
	# IDENTICAL CURSES ARE ONE ROW, with how many to lift beside it (`_tally`): two
	# Injury cards are equal Dictionaries, and the question is how many of them. A
	# CURSED WEAPON is always a row of its own (docs/players-design.md §5): each
	# carries its own uid and roll, so no two are the same.
	var t: Dictionary = _tally(curses + weapons, max_pick)
	for gi in range((t["groups"] as Array).size()):
		var group: Array = t["groups"][gi]
		var e: Dictionary = group[0]
		var btn := Button.new()
		btn.toggle_mode = true
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if weapons.any(func(w): return is_same(w, e)):
			btn.text = "%s — cursed weapon, stuck in your pack" % LootSystem.display_name(e)
		else:
			btn.text = "%s%s — %s" % [LootSystem.display_name(e), _times(group.size()),
				LootSystem.description(e)]
		_body.add_child(_tally_row(t, gi, btn))
	var confirm := UITheme.confirm_button("Lift Selected", Vector2(180, 34))
	confirm.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	confirm.pressed.connect(func():
		var cards: Array = []
		var picked: Array = []
		for e in _tally_chosen(t):
			if weapons.any(func(w): return is_same(w, e)):
				picked.append(e)
			else:
				cards.append(e)
		_report(ScrollSystem.remove_curse_chosen(cards, picked))
		_process_next_request())
	_body.add_child(confirm)

# --- Stun which following enemy (choose up to N) ---------------------------
func _pick_stun(req: Dictionary) -> void:
	var max_pick: int = int(req.get("count", 1))
	var selected: Dictionary = {}   # instance -> true
	_rebuild_panel()
	_body.add_child(_heading("Scare a Monster", ACCENT, 20))
	if GameLoop2.stack.is_empty():
		_body.add_child(_muted("No following enemies to Stun."))
		_report("There was nothing following you to Stun.")
		_body.add_child(_continue_button())
		return
	# ON THE BOARD, the way a Bomb is aimed (the owner, 18 Oct 2026).
	var bodies: Array = GameLoop2.stack.map(func(e): return int(e["instance"]))
	if _overworld != null and _overworld.has_method("begin_board_pick"):
		var ok: bool = _overworld.begin_board_pick({"candidates": bodies,
			"count": max_pick, "exact": false, "verb": "stun", "noun": "enemy",
			"nouns": "enemies", "where": "on the board", "accent": ACCENT},
			func(chosen: Array):
				if not is_instance_valid(self):
					return
				visible = true
				_report(ScrollSystem.stun_enemies_chosen(chosen))
				_process_next_request())
		if ok:
			visible = false
			return
	_body.add_child(_muted("Choose up to %d following enemy to Stun (it loses its next turn — %s)."
		% [max_pick, ScrollSystem.stun_worth()]))
	for entry in GameLoop2.stack:
		var e: GoalEnemyData = entry["enemy"]
		var inst: int = int(entry["instance"])
		var btn := Button.new()
		btn.toggle_mode = true
		btn.text = "%s — %s" % [e.display_name, GameLoop2.goal_text_for(entry)]
		btn.toggled.connect(func(on): _toggle_select(selected, inst, on, max_pick, btn))
		_body.add_child(btn)
	var confirm := UITheme.confirm_button("Stun Selected", Vector2(180, 34))
	confirm.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	confirm.pressed.connect(func():
		_report(ScrollSystem.stun_enemies_chosen(selected.keys()))
		_process_next_request())
	_body.add_child(confirm)

# `value` is what the caller wants back out of `selected` — `true` where the key
# is the answer (an enemy instance), the whole entry where the key is only a way
# to tell two rows apart (a piece of loot, which is identified by type AND id).
func _toggle_select(selected: Dictionary, key, on: bool, max_pick: int, btn: Button,
		value = true) -> void:
	if on:
		if selected.size() >= max_pick:
			btn.set_pressed_no_signal(false)
			return
		selected[key] = value
	else:
		selected.erase(key)

# --- HOW MANY OF EACH: rows of identical things with a count (CountStepper) --
#
# A list that asks for several (lift up to N curses, use N things to evolve,
# destroy N) draws IDENTICAL things as one row and asks how many of it (the owner,
# 5 Dec 2026: "a number selector of how many of a certain item they can select").
# Identical is PackStrip.identical_key: the strip's rule, widened to pack pieces.
#
# A TALLY is the state, a Dictionary the rows' callbacks share:
#   groups   [[thing, …], …]  — PackStrip.group_identical
#   counts   [int, …]         — how many of each group are chosen
#   max      int              — the most across every group
#   buttons / steppers        — group index -> control, kept in step by `_tally_sync`
#   on_change Callable        — the caller's, after every change (its confirm)
# The answer is the first `count` of each group, the things themselves, so every
# caller hands on what it always handed on.
func _tally(things: Array, max_pick: int) -> Dictionary:
	var groups: Array = PackStrip.group_identical(things)
	var counts: Array = []
	counts.resize(groups.size())
	counts.fill(0)
	return {"groups": groups, "counts": counts, "max": max_pick, "buttons": {},
		"steppers": {}, "on_change": Callable()}

func _tally_total(t: Dictionary) -> int:
	var n: int = 0
	for c in t["counts"]:
		n += int(c)
	return n

# The most group `gi` could hold, given what the other groups have taken.
func _tally_room(t: Dictionary, gi: int) -> int:
	var mine: int = int(t["counts"][gi])
	return mini((t["groups"][gi] as Array).size(), int(t["max"]) - (_tally_total(t) - mine))

func _tally_set(t: Dictionary, gi: int, n: int) -> void:
	t["counts"][gi] = clampi(n, 0, _tally_room(t, gi))
	_tally_sync(t)
	var cb: Callable = t["on_change"]
	if cb.is_valid():
		cb.call()

# A press on a row's own button: one more while there is room, none once there is
# not — a plain toggle for a row of one, and the strip's tile click for a stack.
func _tally_bump(t: Dictionary, gi: int) -> void:
	var now: int = int(t["counts"][gi])
	_tally_set(t, gi, now + 1 if now < _tally_room(t, gi) else 0)

# Every row's button shows chosen when any of it is, and every stepper's + stops
# where the total would: a count taken on one row is room lost on the others.
func _tally_sync(t: Dictionary) -> void:
	for gi in (t["buttons"] as Dictionary).keys():
		var b: Button = t["buttons"][gi]
		if is_instance_valid(b):
			b.set_pressed_no_signal(int(t["counts"][gi]) > 0)
	for gi in (t["steppers"] as Dictionary).keys():
		var s: CountStepper = t["steppers"][gi]
		if is_instance_valid(s):
			s.set_limit(_tally_room(t, gi))
			s.set_value(int(t["counts"][gi]))

func _tally_chosen(t: Dictionary) -> Array:
	var out: Array = []
	for gi in range((t["groups"] as Array).size()):
		out.append_array((t["groups"][gi] as Array).slice(0, int(t["counts"][gi])))
	return out

# One group's control: `face` (a toggle Button the caller dressed) and, when the
# group is several and several may be chosen, a CountStepper beside it — or under
# it (`vertical`), for a cell in a grid.
func _tally_row(t: Dictionary, gi: int, face: Button, vertical: bool = false) -> Control:
	face.toggle_mode = true
	face.toggled.connect(func(_on): _tally_bump(t, gi))
	t["buttons"][gi] = face
	# In a grid, a cell keeps its own height: a row where one cell has a stepper
	# under it would otherwise stretch its neighbours to match.
	if vertical:
		face.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if (t["groups"][gi] as Array).size() < 2 or int(t["max"]) < 2:
		return face
	var box: BoxContainer = VBoxContainer.new() if vertical else HBoxContainer.new()
	box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if vertical else Control.SIZE_FILL
	box.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	box.add_child(face)
	if not vertical:
		face.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var stepper := CountStepper.make(0, _tally_room(t, gi), ACCENT)
	stepper.name = "Count"
	stepper.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stepper.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stepper.changed.connect(func(n: int): _tally_set(t, gi, n))
	t["steppers"][gi] = stepper
	box.add_child(stepper)
	return box

# " ×3" after a name that stands for three; nothing for one.
static func _times(n: int) -> String:
	return "  ×%d" % n if n > 1 else ""

# --- Evolve a weapon (docs/loot-passives.md §13) ----------------------------
#
# One section per evolution the weapon can take now: what it becomes, what it
# needs, and — when the run holds MORE eligible things than it needs — which of
# them to use, picked like Identify's pieces. With exactly enough there is nothing
# to choose and the button just goes.
func show_evolve() -> void:
	if carried_index() < 0:
		_finish()
		return
	var weapon = _piece
	_rebuild_panel()
	_body.add_child(_heading("Evolve %s" % LootSystem.display_name(_entry),
		WeaponSystem.WEAPON_COLOR, 20))
	for ready in WeaponSystem.evolutions_ready(weapon):
		var evo: EvolutionData = ready["evo"]
		# A weapon, or a trinket (Ice Armor) — WeaponSystem.result_def says which.
		var into_name: String = WeaponSystem.result_name(evo)
		var cands: Array = ready["candidates"]
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", UITheme.GAP_TIGHT)
		var art := UITheme.crisp_tex(WeaponSystem.result_art(evo), 56)
		art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(art)
		box.add_child(_heading("→ %s" % into_name, UITheme.GOLD, 17))
		box.add_child(_muted(WeaponSystem.result_description(evo)))
		box.add_child(_muted("Needs %s — %s." % [WeaponSystem.need_words(evo),
			"used up" if evo.consumes else "kept"]))
		var go := UITheme.confirm_button("Evolve into %s" % into_name, Vector2(0, 34))
		var answer: Callable
		if cands.size() > evo.need_count:
			box.add_child(_muted("Choose %d to use:" % evo.need_count))
			var pick := HFlowContainer.new()
			pick.add_theme_constant_override("h_separation", UITheme.GAP_SNUG)
			pick.add_theme_constant_override("v_separation", UITheme.GAP_SNUG)
			# Identical candidates are one button with how many to use beside it
			# (`_tally`): Thunder Loop wants Duplicators, and a Duplicator run holds
			# dozens of the same one.
			var t: Dictionary = _tally(cands, evo.need_count)
			t["on_change"] = func(): go.disabled = _tally_total(t) != evo.need_count
			for gi in range((t["groups"] as Array).size()):
				var group: Array = t["groups"][gi]
				var c: Dictionary = group[0]
				var b := Button.new()
				b.toggle_mode = true
				b.text = WeaponSystem.candidate_name(c) + _times(group.size()) \
					+ ("  (relic)" if String(c["kind"]) == "item" else "")
				pick.add_child(_tally_row(t, gi, b))
			box.add_child(pick)
			go.disabled = true
			answer = func(): return _tally_chosen(t)
		else:
			var all_of_them: Array = cands.slice(0, evo.need_count)
			box.add_child(_muted("Uses: %s." % ", ".join(PackedStringArray(
				all_of_them.map(WeaponSystem.candidate_name)))))
			answer = func(): return all_of_them
		go.pressed.connect(func(): _do_evolve(evo, answer.call()))
		box.add_child(go)
		_body.add_child(box)
	# A passive piece has no intro to go back to: its screen was this one.
	var passive: bool = not LootSystem.is_weapon(weapon) and LootPassives.is_passive(weapon)
	var back := UITheme.quiet_button("Cancel" if passive else "Back", Vector2(120, 34))
	back.pressed.connect(_finish if passive else _show_intro)
	_body.add_child(back)

func _do_evolve(evo: EvolutionData, chosen: Array) -> void:
	var at: int = carried_index()
	var grown: Dictionary = WeaponSystem.evolve(at, evo, chosen) if at >= 0 else {}
	if grown.is_empty():
		Notifications.notify("It could not evolve — what it needs has changed.", UITheme.DANGER)
		_show_intro()
		return
	used.emit()
	_finish()

# --- Teleport — fulfilled by the overworld --------------------------------
#
# The one op on either consumable that resolves nowhere near the system that owns
# it: `read_scroll` and `take_pill` hand back a request and are finished, so the
# line saying where you ended up can only come from whoever moved you.
func _do_teleport(req: Dictionary) -> void:
	var landed: String = ""
	# Held until this screen closes (Overworld2.hold_arrival): the line that says
	# where you are going is read BEFORE the board moves under it.
	_hold_arrival()
	if _overworld != null and _overworld.has_method("loot_teleport"):
		# It writes its own log line — it is the overworld's move, and it happens
		# whether a modal asked for it or not — so this only picks the sentence up.
		landed = String(_overworld.loot_teleport(req))
	if landed != "":
		_report(landed, false)
	else:
		# No overworld to move you, or nowhere on it to go. Either way the piece was
		# spent, so the outcome says the nothing that happened rather than reporting
		# an empty screen.
		_report("It fizzles — you do not move.")
	_process_next_request()

# The three CARD teleports (docs/cards-design.md §5) — the bus, the nearest
# shop, the starting game. Separate from `_do_teleport` above because they are a different
# question of the overworld: that one is measured in steps from the Amulet and
# these name a destination outright. Same shape of answer, and the same reason it
# has to come back from whoever moved you.
func _do_card_teleport(req: Dictionary) -> void:
	var landed: String = ""
	_hold_arrival()
	if _overworld != null and _overworld.has_method("card_teleport"):
		landed = String(_overworld.card_teleport(req))
	# `card_teleport` writes its own log line for every outcome it has, the "nowhere
	# to go" one included — so this only picks the sentence up, and the fallback is
	# for having no map at all.
	_report(landed if landed != "" else "It fizzles — you do not move.", false)
	_process_next_request()

# --- ? Card: copy a usable relic's effect ----------------------------------
#
# The candidates are USABLE relics, and copying one spends nothing of theirs
# (CardSystem.copyable_items / copy_item). The rows carry each relic's own
# description, because the player is choosing between EFFECTS here rather than
# between names — a pack of five actives is five sentences, not five nouns.
func _pick_copy_item(req: Dictionary) -> void:
	var candidates: Array = req.get("candidates", [])
	if _pick_in_pack({"candidates": candidates, "count": 1, "exact": true,
			"verb": "copy its effect (it keeps its uses)"}, func(chosen: Array):
				_report(CardSystem.copy_item(chosen[0]))
				_process_next_request()):
		return
	_rebuild_panel()
	_body.add_child(_heading("Copy an Item", ACCENT, 20))
	if candidates.is_empty():
		_body.add_child(_muted("You are carrying nothing usable to copy."))
		_report("There was nothing usable in the pack to copy.")
		_body.add_child(_continue_button())
		return
	_body.add_child(_muted("Choose one — the card copies its effect and the item keeps its uses."))
	for it in candidates:
		if not (it is ItemData):
			continue
		var item: ItemData = it
		var btn := Button.new()
		btn.text = "%s — %s" % [item.display_name, LootSystem.item_text(item)]
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# ONE PRESS AND IT IS DONE, where the other pickers toggle and confirm. Those
		# choose UP TO N and need a commit step for the count; this chooses exactly
		# one, and a confirm button under a single selection is a second click that
		# asks nothing.
		btn.pressed.connect(func():
			_report(CardSystem.copy_item(item))
			_process_next_request())
		_body.add_child(btn)

# --- Prepared: destroy N carried pieces, chosen -----------------------------
#
# EXACTLY N, or every piece when the pack holds fewer (the owner, 18 Oct 2026: the
# card can be played with fewer than two). The confirm stays off until the count is
# met, because "destroy 2" is the price of the cards and not a ceiling on it. The
# candidates are the pack as it stood when the card was played, so the cards it
# hands over cannot be fed straight back into it.
func _pick_destroy(req: Dictionary) -> void:
	var candidates: Array = []
	for e in req.get("candidates", []):
		# A curse that cannot be destroyed is not on offer (docs/loot-passives.md §18).
		if e is Dictionary and GameState.loot_items.any(func(x): return is_same(x, e)) \
				and GameState.can_destroy(e):
			candidates.append(e)
	var need: int = mini(int(req.get("count", 1)), candidates.size())
	# Nightmare's pick is this one, owing copies of what it destroys.
	var copies: int = int(req.get("copies", 0))
	if need > 0 and _pick_in_pack({"candidates": candidates, "count": need, "exact": true,
			"verb": "destroy" if copies <= 0 else "destroy (%d copies of it arrive next game)" % copies,
			"accent": UITheme.DANGER}, func(chosen: Array):
				_report(CardSystem.destroy_chosen(chosen, copies))
				_process_next_request()):
		return
	_rebuild_panel()
	_body.add_child(_heading("Destroy Loot", ACCENT, 20))
	if need <= 0:
		_report("There was nothing else in the pack to destroy.")
		_body.add_child(_muted("There is nothing else in your pack to destroy."))
		_body.add_child(_continue_button())
		return
	_body.add_child(_muted("Choose %d to destroy." % need if copies <= 0 else
		"Choose 1 to destroy. %d copies of it arrive at the start of your next game." % copies))
	var confirm := UITheme.confirm_button("Destroy Selected", Vector2(180, 34))
	confirm.disabled = true
	var grid := GridContainer.new()
	grid.columns = LootGrid.COLS
	grid.add_theme_constant_override("h_separation", UITheme.GAP_SNUG)
	grid.add_theme_constant_override("v_separation", UITheme.GAP_SNUG)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# Identical pieces are one cell, with ×N on it and how many to destroy under it
	# (`_tally`). This grid shows no pack positions, so two identical cells were
	# already the same choice; the pack itself (`_pick_in_pack`) still has each
	# piece clicked where it sits, since there a copy's neighbours tell it apart.
	var t: Dictionary = _tally(candidates, need)
	t["on_change"] = func(): confirm.disabled = _tally_total(t) != need
	for gi in range((t["groups"] as Array).size()):
		var group: Array = t["groups"][gi]
		var btn := _pick_cell(group[0])
		if group.size() > 1:
			btn.add_child(PackStrip.count_badge(group.size()))
		grid.add_child(_tally_row(t, gi, btn, true))
	_body.add_child(grid)
	confirm.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	confirm.pressed.connect(func():
		_report(CardSystem.destroy_chosen(_tally_chosen(t), copies))
		_process_next_request())
	_body.add_child(confirm)

# --- Bloodletting / Offering: hand out charges, one pick each ---------------
#
# Relics with a bar, wands, weapons and food: everything a charge can land on
# (GameState.chargeable_things). ONE PICK PER CHARGE (the owner, 17 Nov 2026:
# "pick charges one at a time in the same way you pick things on that screen"):
# Offering's four can go 2 + 1 + 1 across three things, or all four on one. After
# each pick the request comes back with one fewer charge and the candidates read
# afresh, so a thing a charge has just filled is no longer offered. What landed is
# reported once, when the last charge is placed or nothing has room left.
func _pick_charge(req: Dictionary) -> void:
	var left: int = int(req.get("amount", 1))
	var total: int = int(req.get("of", left))
	var landed: Dictionary = req.get("landed", {})   # name -> charges taken
	var candidates: Array = req.get("candidates", []).filter(func(t):
		return GameState.charge_thing_room(t) > 0)
	if left <= 0 or candidates.is_empty():
		_finish_charges(landed, left, total)
		return
	var step: String = "give charge %d of %d" % [total - left + 1, total] if total > 1 \
		else "give 1 charge"
	var on_pick := func(thing):
		var name: String = GameState.charge_thing_name(thing)
		if GameState.charge_thing(thing, 1):
			landed[name] = int(landed.get(name, 0)) + 1
		_requests.push_front({"kind": "charge_loot", "amount": left - 1, "of": total,
			"landed": landed, "candidates": GameState.chargeable_things()})
		_process_next_request()
	if _pick_in_pack({"candidates": candidates, "count": 1, "exact": true,
			"verb": step}, func(chosen: Array): on_pick.call(chosen[0])):
		return
	_rebuild_panel()
	_body.add_child(_heading("Give %s" % Plural.count(left, "Charge"), ACCENT, 20))
	_body.add_child(_muted("Choose where charge %d of %d goes. Each fills to its top and no further."
		% [total - left + 1, total] if total > 1 else "Choose one. It fills to its top and no further."))
	for thing in candidates:
		var btn := Button.new()
		btn.text = "%s — %d to fill" % [GameState.charge_thing_name(thing),
			GameState.charge_thing_room(thing)]
		btn.pressed.connect(func(): on_pick.call(thing))
		_body.add_child(btn)

# Every charge placed, or nothing left with room for the rest: one line for the lot.
func _finish_charges(landed: Dictionary, left: int, total: int) -> void:
	# The whole pick is ONE effect that charged something, however many charges it
	# placed (Hairpin's count, docs/achievements.md) — counted here, once, at the end.
	if not landed.is_empty():
		GameStats.note_effect_charge()
	var parts := PackedStringArray()
	for name in landed:
		parts.append("%s takes %s" % [name, Plural.count(int(landed[name]), "Charge")])
	var line: String = ", ".join(parts) + "." if not parts.is_empty() \
		else "There was nothing to charge."
	if left > 0 and not parts.is_empty():
		line += " Nothing else had room for the other %d." % left
	elif left > 0 and total > 0 and parts.is_empty():
		line = "You are carrying nothing that takes a charge."
	_report(line)
	_process_next_request()

# --- Exhume: bring back one destroyed piece ----------------------------------
#
# Anything on the run's destroyed pile (GameState.destroyed_loot) — binned by hand
# or destroyed by an effect — and the player picks which. It comes back the way any
# handed-over piece does, offered, so a full pack still gets asked.
func _pick_exhume(_req: Dictionary) -> void:
	_rebuild_panel()
	_body.add_child(_heading("Exhume", ACCENT, 20))
	if GameState.destroyed_loot.is_empty():
		_body.add_child(_muted("Nothing has been destroyed yet."))
		_report("Nothing has been destroyed for it to bring back.")
		_body.add_child(_continue_button())
		return
	_body.add_child(_muted("Choose one to bring back."))
	var grid := GridContainer.new()
	grid.columns = LootGrid.COLS
	grid.add_theme_constant_override("h_separation", UITheme.GAP_SNUG)
	grid.add_theme_constant_override("v_separation", UITheme.GAP_SNUG)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# Newest first: what was just burned is usually what is wanted back.
	for i in range(GameState.destroyed_loot.size() - 1, -1, -1):
		var at: int = i
		var btn := _pick_cell(GameState.destroyed_loot[i])
		btn.toggle_mode = false
		btn.pressed.connect(func():
			_report(CardSystem.exhume_chosen(at))
			_process_next_request())
		grid.add_child(btn)
	_body.add_child(grid)

# --- Wand of Wishing: obtain any item in the game --------------------------
#
# The full-catalog picker, which is the overworld's own screen (obtain_any_item)
# and was the relic's before the wand took the effect over. It is fulfilled rather
# than drawn here for the reason the teleports are: the screen it opens is a
# RewardScreen the size of the page, and this modal is a 440px panel sitting on top
# of the very thing it would have to cover.
#
# THE OUTCOME SCREEN DOES NOT WAIT FOR IT. The picker closes on its own and hands
# the item over through its own path, so this reports that the choice was offered
# and moves on — a modal that blocked would leave the wand's summary sitting behind
# a screen the player has already finished with.
func _do_obtain_item(_req: Dictionary) -> void:
	if _overworld != null and _overworld.has_method("obtain_any_item"):
		_overworld.obtain_any_item()
		_report("The wand grants a wish — take any item in the game.")
	else:
		_report("It fizzles — there is nowhere to make the wish.")
	_process_next_request()

# Add a line to what the outcome screen will say. `log_it` because every other line
# on that screen came back through `use_loot` and was written to the run log in
# `_on_read`, and a fulfilment's line has to reach both — except where whoever
# fulfilled it has already logged its own. The log and the screen must never be
# able to say different things, or say the same thing twice.
# Silently ignores "" so a caller can hand over whatever it has.
func _report(line: String, log_it: bool = true) -> void:
	if line == "":
		return
	_outcome_logs.append(line)
	if log_it:
		GameLog.add(line, ACCENT)

# ---------------------------------------------------------------------------
# What it did
# ---------------------------------------------------------------------------

# THE SCREEN THAT SAYS WHAT HAPPENED. Taking a pill used to close this modal the
# instant it resolved, which meant the answer to "what did that do to me" was a
# couple of lines in the run log on the far side of the page — the one place the
# player was not looking, having just been looking here. On an UNIDENTIFIED capsule
# that is the entire minigame: the whole reason to swallow an unknown pill is to
# find out what it was, and finding out was happening off-screen.
#
# So the piece gets one more screen. It is the same furniture as the intro — the
# art, the name, the chips — said in the past tense, with the effect underneath it:
#
#   * WHAT IT TURNED OUT TO BE, when this use is what identified it. The capsule is
#     right there above the line, so "this one is Bad Trip" is the colour being
#     named without the colour ever having to be written down (see LootDiscoveries
#     for why the run never spells a colour out).
#   * WHAT IT DID, as the lines the effect itself reported — the same ones the log
#     gets, so the two can never say different things.
#   * WHERE YOUR HEALTH LANDED, when it moved. "You lose 4 Health" is the size of
#     the hit; the number that decides what to do next is the one left afterwards.
# THERE IS NO OUTCOME SCREEN. There used to be one — art, name, chips, the effect
# lines, the Health, and a Done button — and it was a whole screen asking the
# player to acknowledge a thing they had just chosen to do. Reading a scroll is
# one decision, and it was costing two clicks and a full-screen wipe of the board
# the scroll had just changed. Worse, the screen COVERED that board: the fire it
# lit, the body it stunned and the square it teleported you to were all behind the
# report describing them.
#
# So the modal closes on resolve and the account goes where the run's other
# accounts already go. That is not a downgrade: every effect line was ALREADY
# being written to the log by `_on_read` before this screen drew it a second time.
# What is written here is only the handful of facts the log did not already carry.
func _report_outcome() -> void:
	# The piece stopped being a gamble. A TOAST rather than a log line, because it
	# is news about the player's knowledge rather than about the board, and it is
	# the one thing on this path they might act on straight away.
	if _newly_learned:
		Notifications.notify("You know what this one is now." if not _is_pill()
			else "Now you know what this capsule is.", PillSystem.PILL_COLOR)

	# WHOSE LINES THOSE WERE. Echo Chamber's copies resolve into the same merged
	# `logs` as the piece's own, so a run holding the relic wrote four pieces' worth
	# of effects to the log and, without this, no account of where three of them
	# came from.
	if not _echoed.is_empty():
		GameLog.add("Echo Chamber also used: %s."
			% ", ".join(PackedStringArray(_echoed)), ACCENT)

	# WHAT IS LEFT IN IT — the line only a wand gets. Every other piece is gone by
	# now; a wand is usually still in the pack, and "5 charges left" is the answer
	# to the question the player is actually asking, which is whether to do it
	# again. `_entry` carries the count as it stood when the charge came off.
	if LootSystem.is_wand(_entry):
		var bar: Array = LootSystem.charges(_entry)
		var left: int = int(bar[0])
		GameLog.add("The wand is spent." if left <= 0
			else "%d of %s left." % [left, Plural.count(int(bar[1]), "charge")],
			UITheme.TEXT_DIM if left <= 0 else WandSystem.WAND_COLOR)

	# A piece whose ops ALL no-opped (a charge into a pack with nothing chargeable,
	# an Amnesia with nothing to forget) wrote nothing to the log, and silence
	# after a click reads as a click that did not register. It is the one case that
	# still needs saying out loud.
	_show_outcome()

# THE SCREEN THAT SAYS WHAT HAPPENED, and the reason it is back.
#
# It was dropped because it "asked the player to acknowledge a thing they had just
# chosen to do". That is true of a scroll whose sentence the player had just read
# off the screen before it — and false of everything else this door opens. Using a
# piece can move you across the map, burn three squares, charge a wand, lift a
# curse, fire Echo Chamber's three copies of the last things you used, or do
# nothing at all; the log line went past under a board that had changed, and a
# player who looked away for a second had no way back to it.
#
# WHAT IT MAY NOT DO IS IDENTIFY THE PIECE FOR FREE. Using an unidentified pill
# that had no visible effect must not come back "Bad Trip: -1 Health" — the mask
# is the gamble, and this screen is not a way around it. So the words are the
# lines the systems actually WROTE: what happened, in the terms it happened in. A
# piece that is still unidentified and wrote nothing says so and stays a mystery,
# which is itself the honest answer — you took it and could not tell.
# THIS USE KILLED YOU (Overworld2._hold_death). The death is noticed a frame after
# the Health came off (GameLoop2._check_death is deferred), so the outcome is
# usually already up when this is called: it is drawn again with the death on it.
# The run's end screen waits for this one to close.
var _fatal: bool = false
var _at_outcome: bool = false

func mark_fatal() -> void:
	if _fatal:
		return
	_fatal = true
	if _at_outcome:
		_show_outcome()

func _show_outcome() -> void:
	_at_outcome = true
	_rebuild_panel()
	var art: TextureRect = LootSystem.art_tex(_entry, 72)
	art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_body.add_child(art)
	# `display_name` is already the masked one for a piece still unidentified (its
	# colour or its material), so the heading cannot leak what the body is careful
	# not to.
	_body.add_child(_heading("%s %s" % [LootSystem.glyph(_entry),
		LootSystem.display_name(_entry)], ACCENT, 20))
	if _newly_learned:
		_body.add_child(_chip_row([UITheme.chip("Identified", UITheme.SUCCESS)]))
	elif not LootSystem.is_identified(_entry):
		_body.add_child(_chip_row([UITheme.chip("Unidentified", UITheme.TEXT_DIM)]))

	if _outcome_logs.is_empty():
		# NOTHING OBSERVABLE. Two different sentences, because they are two different
		# facts: an identified piece that no-opped (a charge into a pack with nothing
		# chargeable) really did nothing, while an unidentified one that no-opped may
		# have done something you simply cannot see yet — and saying which it was
		# would be the identification the player has not earned.
		if LootSystem.is_identified(_entry):
			_body.add_child(_muted("Nothing happens."))
		else:
			_body.add_child(_heading("???", UITheme.TEXT_DIM, 20))
			_body.add_child(_muted("Nothing you can feel."))
	else:
		for line in _outcome_logs:
			_body.add_child(_muted("→  %s" % line))
	if not _echoed.is_empty():
		_body.add_child(_muted("Echo Chamber also used: %s."
			% ", ".join(PackedStringArray(_echoed))))

	if _fatal:
		_body.add_child(_heading("💀  That was the last of your Health — %d / %d." % [
			GameState.hp, GameState.max_hp], UITheme.DANGER, UITheme.FONT_LEAD))
	var done := UITheme.confirm_button("Continue" if _fatal else "Done", Vector2(150, 34))
	done.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	done.pressed.connect(_finish)
	_body.add_child(done)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _continue_button() -> Button:
	var b := UITheme.confirm_button("Continue", Vector2(150, 34))
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(_process_next_request)
	return b

func _hold_arrival() -> void:
	if _overworld != null and _overworld.has_method("hold_arrival"):
		_overworld.hold_arrival()

# A held teleport lands when the screen goes, however it goes.
var _arrival_released: bool = false

func _release_arrival() -> void:
	_arrival_released = true
	if _overworld != null and is_instance_valid(_overworld) \
			and _overworld.has_method("release_arrival"):
		_overworld.release_arrival()

# Taken down without _finish: release on the PAGE's next idle step, not here. Here
# the tree is busy removing this screen, and the arrival opens the game's card —
# an add_child Godot refuses mid-removal ("Parent node is busy setting up
# children"), so the card the teleport owed never appeared.
func _exit_tree() -> void:
	if _arrival_released:
		return
	_arrival_released = true
	if _overworld != null and is_instance_valid(_overworld) \
			and _overworld.has_method("release_arrival"):
		_overworld.release_arrival.call_deferred()

func _finish() -> void:
	_release_arrival()
	finished.emit()
	if _layer != null:
		_layer.queue_free()
	else:
		queue_free()

func _rebuild_panel() -> void:
	for c in get_children():
		c.queue_free()
	# AS TALL AS WHAT IT SAYS, up to the 420px it always scrolled at. It was a fixed
	# 440x460 whatever it held, so "It smashes. Nothing happens." and its Done
	# button sat in the top quarter of a panel that was three-quarters empty (the
	# test bot's screen gallery, 10 Dec 2026). The panel is given a width only, and
	# the scroll is fitted to its body once that has wrapped (_fit_scroll).
	_panel = ModalScaffold.build_panel(self, ACCENT, Callable(), Vector2(440, 0))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(BODY_W, BODY_MAX_H)
	_scroll = scroll
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	margin.add_child(scroll)
	_panel.add_child(margin)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", UITheme.GAP_WIDE)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)
	# Built, a wrapping label has no width and reports a line per word, so the
	# first measure is too tall; the body settling is what says how tall it is.
	_body.minimum_size_changed.connect(_fit_scroll, CONNECT_DEFERRED)
	_fit_scroll.call_deferred()

# The scroll at its body's height, never past BODY_MAX_H: a long list of pieces
# to pick from still scrolls where it always did.
func _fit_scroll() -> void:
	if _scroll == null or not is_instance_valid(_scroll) or _body == null \
			or not is_instance_valid(_body) or _body.get_parent() != _scroll:
		return
	var want: float = minf(_body.get_combined_minimum_size().y, BODY_MAX_H)
	if not is_equal_approx(_scroll.custom_minimum_size.y, want):
		_scroll.custom_minimum_size.y = want

func _heading(text: String, color: Color, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

# A centred row of chips — what this is, and what it would do to you.
func _chip_row(chips: Array) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UITheme.GAP_SNUG)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for c in chips:
		row.add_child(c)
	return row

func _muted(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
