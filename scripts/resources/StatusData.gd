class_name StatusData
extends ContentData

# Static definition of a STATUS — the games-first redesign's balance lever
# (docs/games-first-redesign.md §13). A status is first of all a CLAUSE bolted
# onto the run's goals, which is the only currency this game has, and that is why
# a location, an item, or a scroll can reach into the run's difficulty without any
# of them knowing what a goal is.
#
# It is ALSO, since the combat expansion, a modifier on the board: a Strength
# stack makes an enemy hit harder, a Dexterity stack gives it a shield to spend, a
# Speed stack walks it a tile closer, and Marked doubles what lands on whoever is
# wearing it. That side is `combat`, at the bottom of the exports, and it is the
# only part of a status that touches a number rather than a goal. The PLAYER has a
# combat side of its own, `player_combat`, because the player does different
# things on the board: Strength on you adds Stun to every stun you cause, and
# Dexterity adds Shields to every Shield loot gives you.
#
# A status has TWO GOAL SIDES, `on_player` and `on_enemy`, authored independently
# in the sheet so its halves can do genuinely different things (Marked taxes every
# goal on the player's side and pays out on the enemy's). Each side names a MODE,
# and the mode is the whole of what that side does:
#
#   goal     a standing objective of the holder's own — "If <condition>, gain
#            <reward>". On the player it is an extra checklist row, offered every
#            game and paid every time it is met.
#   clause   ANDed onto goals and REQUIRED: the goal is not met until both were
#            done. On an enemy it tightens that enemy's goal; on the player it
#            tightens EVERY enemy's goal.
#   bonus    an OPTIONAL objective — "and if <condition>, gain <reward>" —
#            claimable for its reward and free to skip.
#   demand   an obligation of the holder's own with a PRICE for missing it — "you
#            must <condition>, or <penalty>". The mirror image of a `goal`: the
#            payload is what is owed rather than what is earned, so it lives in
#            `penalty` instead of `reward`. Burn's player side, and the only mode
#            that costs something for a game where nothing happened.
#   instead  an ALTERNATIVE way to satisfy the goal it hangs off — "<goal> or
#            instead <condition>". Clearing a goal through one means its own
#            condition was never set, so the run banks no record of the beat: no
#            "beaten in <game>" tally and no note. Burn's enemy side.
#
# Because the mode says what a side does, `kind` (Buff / Debuff) drives no
# mechanic at all: it is the HUD tint and the collection filter, nothing more.
# Who feels what on the board is spelled out per holder (`combat`,
# `player_combat`) rather than inferred from the word.
#
# Source-of-truth content lives in the `statuses2.0` sheet of
# tools/Roguelikes.xlsx and is generated into data/statuses2.0/*.tres by
# tools/generate_status_tres.py.

# The two sides, named so callers read as `status.condition_text(StatusData.PLAYER, n)`
# rather than passing a bare string nobody can typo-check.
const PLAYER := &"player"
const ENEMY := &"enemy"

# id, display_name and file are ContentData's.

# Buff or Debuff (the sheet's Type column), lowercased. FLAVOUR ONLY — see the
# header. Kept because it is how the player thinks about a status and how the
# collection groups them.
@export var kind: StringName = &"buff"

# The statuses this one CANCELS on an enemy (the sheet's `Cancels`; the owner,
# 29 Nov 2026: Burn and Freeze). When either lands on a body carrying the other,
# both come off and neither stays (GameLoop2._add_status_to). Written both ways
# round in the sheet, which the generator checks.
@export var cancels: PackedStringArray = PackedStringArray()

func cancels_status(other: StringName) -> bool:
	return cancels.has(String(other))

# The real roguelike the status is lifted from (Slay the Spire, Mewgenics).
# Informational, same role as GoalEnemyData.source_game.
@export var source_game: String = ""

# NO `on_player_text` / `on_enemy_text`. The sheet's prose for each side used to
# be copied in here "for tooltips and the collection screen", and in the end no
# tooltip and no screen ever read it — the engine builds every word it shows from
# the side blocks below (`condition_text` and friends), so those two fields were
# generated on every build and read by nothing.
#
# That is not a tidy-up, it is the removal of a hiding place. Both of the content
# errors this area has produced lived in exactly those fields and nowhere else:
# Marked shipped `achivements` for weeks, and the player/enemy sides disagreed
# about whether a clause meant a RUN or a GAME. Neither reached a player, neither
# failed a test, and neither could — nothing looked at them. A field maintained
# like content and invisible like a comment collects errors.
#
# THE PROSE STILL EXISTS, in the workbook, where it is the human-readable column
# a goal is authored in. What changed is that it is now CHECKED there rather than
# mirrored here: `tools/apply_goals_sheet.py` splices the authored goal back into
# the `Gain "…"` shape and fails loudly if that shape breaks, and `--check` runs
# on every push.

# How the sheet says stacks combine ("Intensity" for most of the roster — a second
# application raises X rather than starting a second timer).
@export var stackable: String = "Intensity"

# The stack CEILING the Stackable cell authored ("Max: 3"), or 0 for a status that
# climbs forever. No status authors one today: Burn's (for the old 4-X condition)
# was dropped on 22 Nov 2026. Enforced where stacks are added — GameState.apply_status
# for the player, GameLoop2._add_status_to for a body — so nothing can route
# around it.
@export var max_stacks: int = 0

# How the status DEPLETES, verbatim from the sheet's Decrease column ("N/A", "On
# Completion"). The prose is what the player is shown; the rule it stands for is
# already baked into each side's `decay` by the generator, so nothing dispatches
# on this string — see decays().
@export var decrease: String = "N/A"

# HOW THE BOARD WEARS A STACK AWAY, when the goal side is not what depletes it —
# the other half of the sheet's Decrease column. One of:
#
#   ""        never. `decrease` is N/A or On Completion, and `decays()` is the rule.
#   "attack"  a stack goes when the body ATTACKS (Bleed, "On Trigger"). Swinging is
#             the trigger, not the coin flip inside it: a Bleed that only wore off
#             on a successful roll would last twice as long as it reads.
#   "turn"    a stack goes at the end of every turn the body takes (Stun, "Each
#             Turn"), which is what "lasts for X turns" means.
#   "game"    a stack goes at the end of every game the PLAYER holds it, and never
#             on an enemy ("Each Game": Burn and Marked, the owner, 22 Nov 2026).
#
# ON THE PLAYER BOTH OF THEM MEAN "PER GAME" (`wears_per_game`). The player does
# not attack and does not take turns — the game IS their turn — and that is what
# "This lasts for X games" on Bleed's and Stun's player sides is saying. One column
# carrying a rule for each end of the board is not a compromise: the two ends
# measure time differently, and a status that lasts "three" has to mean three of
# whatever the holder counts in.
@export var wear: String = ""

# THE TWO SIDES. Each is either {} (this side does nothing) or:
#   {"mode": "goal"|"clause"|"bonus"|"demand"|"instead",
#    "condition": String,        the challenge clause, with {expr} holes over X
#    "condition_any_time": String  OPTIONAL — the same clause worded for a body
#                                whose goal is answered ANY TIME (see below)
#    "reward": Array,            EffectSystem effect dicts, {expr} holes in `scaled`
#    "reward_text": String,      human wording for the payout
#    "penalty": Array,           what MISSING it costs (a `demand` only)
#    "penalty_text": String,     human wording for that price
#    "decay": bool}              completing it sheds one stack
@export var on_player: Dictionary = {}
@export var on_enemy: Dictionary = {}

# THE COMBAT SIDES. Everything above rewrites GOALS; these are the part of a
# status that touches a number on the board, one per holder, like the goal sides.
#
# `combat` is what it does to an ENEMY carrying it (`combat_text` the sheet's
# prose) — {} for a status that does nothing to one in combat, else some of:
#
#   damage_dealt        String expr over X   this thing's hits land for that much more
#   damage_taken        String expr over X   hits on this thing land for that much more
#   damage_dealt_mult   float                flat multiplier on what it deals
#   damage_taken_mult   float                flat multiplier on what it takes
#   shield              String expr over X   shield points granted when it lands
#   tile_move           String expr over X   extra columns closed per step
#   pierce_shields      bool                 damage at this thing ignores shields
#   recoil              String expr over X   damage this thing does to ITSELF when
#                                            it attacks, PER ROLL — see recoil_rolls
#   recoil_stun         String expr over X   …or Stun it lays on itself, the same
#                                            rolls (Bleed, since 6 Dec 2026)
#   recoil_chance       int (percent)        the odds one roll of it bites
#   recoil_stun_chance  int (percent)        the same, written beside recoil_stun
#   skip_turn           bool                 this thing does not act on its turn
#
# The additive fields scale with the stack count; the MULTIPLIERS deliberately do
# not. Marked doubles damage at one stack and at four — a doubling that compounded
# per stack would turn a board where hits are worth 1 into one where they are
# worth 16, off a status the player never chose to stack.
@export var combat_text: String = ""
@export var combat: Dictionary = {}

# What it does to the PLAYER carrying it (the sheet's `Player Combat` prose and
# `Player Combat Effect` code). Its own fields, because the player never swings,
# takes a turn or walks a column — on the player, STUN is the damage:
#
#   stun_dealt          String expr over X   +that much Stun on every stun the
#                                            player causes (GameLoop2.player_stun)
#   shields_gained      String expr over X   +that many on every Shield gain loot
#                                            hands out (GameState.grant_run_stat)
#   damage_taken        String expr over X   hits on the player land for more
#   damage_taken_mult   float                Marked's x2
#   pierce_shields      bool                 hits on the player ignore Shields
#
# It replaced an `EnemyOnly` flag (20 Nov 2026) that could only say "the player
# feels the enemy side too": a buff had nothing to give the player, and a debuff
# could only be a copy of its enemy half. Marked's cell is that copy, written out.
@export var player_combat_text: String = ""
@export var player_combat: Dictionary = {}

# The art base name (`file`, ContentData) is under res://images2.0/statuses/ (the
# sheet's Image column).

@export var image: Texture2D

# --- kind (flavour) -------------------------------------------------------

func is_buff() -> bool:
	return kind == &"buff"

func is_debuff() -> bool:
	return kind == &"debuff"


# --- sides ----------------------------------------------------------------

# One side's block, or {} when that side is inert.
func side(which: StringName) -> Dictionary:
	return on_enemy if which == ENEMY else on_player

# What `which` side DOES: &"goal", &"clause", &"bonus", or &"" when inert.
func mode_for(which: StringName) -> StringName:
	return StringName(String(side(which).get("mode", "")))

func has_side(which: StringName) -> bool:
	return mode_for(which) != &""

func is_goal(which: StringName) -> bool:
	return mode_for(which) == &"goal"

func is_clause(which: StringName) -> bool:
	return mode_for(which) == &"clause"

func is_bonus(which: StringName) -> bool:
	return mode_for(which) == &"bonus"

# An obligation with a price for missing it (Burn on the player).
func is_demand(which: StringName) -> bool:
	return mode_for(which) == &"demand"

# An alternative that satisfies the goal it hangs off (Burn on an enemy).
# A row the player may tick any time on the ENEMY, which switches on this status's
# combat side on that body (Poison). GameLoop2.set_triggered / is_triggered.
func is_trigger(which: StringName) -> bool:
	return mode_for(which) == &"trigger"

func is_alternative(which: StringName) -> bool:
	return mode_for(which) == &"instead"

# A row offered on the ENEMY every game it stands (Freeze, the owner, 29 Nov 2026):
# ticked, it arms; the report pays its reward on that body
# (GameLoop2._pay_every_game_rows). Never on the player.
func is_every_game(which: StringName) -> bool:
	return mode_for(which) == &"every_game"

# Does a body whose goal is beaten while this side's row is ticked FREEZE where it
# stood (a Frozen Body unit) instead of coming off the board? The reward's
# `freeze_body` (GameLoop2._freeze_remains).
func freezes_when_beaten(which: StringName) -> bool:
	for raw in side(which).get("reward", []):
		if raw is Dictionary and String((raw as Dictionary).get("type", "")) == "freeze_body":
			return true
	return false

# Whether completing this side sheds a stack. Set from the sheet's Decrease column
# — see `decrease` for the prose it was read from.
func decays(which: StringName) -> bool:
	return bool(side(which).get("decay", false))

# A side the player TICKS on the report checklist, whether or not it pays: a goal,
# a bonus, or a demand. A clause has nothing to tick — it is folded into the goal
# it taxes — and an `instead` is ticked against the BODY it hangs off rather than
# as an objective of the player's own.
#
# A demand is in here because it is answered the same way and by the same
# checkbox, and the answer matters even more: an unticked goal merely pays
# nothing, an unticked demand bites (see GameLoop2._resolve_status_demands).
func is_claimable(which: StringName) -> bool:
	var m: StringName = mode_for(which)
	return m == &"goal" or m == &"bonus" or m == &"demand"

# What this status is allowed to climb to. `wanted` past the authored ceiling is
# clamped; an unauthored ceiling (0) lets it through unchanged.
func cap_stacks(wanted: int) -> int:
	return wanted if max_stacks <= 0 else mini(wanted, max_stacks)

func is_capped() -> bool:
	return max_stacks > 0

# --- text -----------------------------------------------------------------

# What a frozen body IS, in the one place the hover card and the tooltip take it
# from (GameLoop2._freeze_remains does it, the board draws it).
# Whether a hover adds the "On the board: ..." line. Not for Stun, whose own
# sentence already is its board effect ("loses its turn" twice over otherwise).
func _says_board_line(which: StringName) -> bool:
	return combat_applies(which) and id != &"stun"

# What Stun does, in the three places it is said (the owner, 20 Dec 2026): the
# keyword's hover says both halves, a body's hover the enemy's, yours your own.
const STUN_TEXT := "An enemy loses 1 turn per stack: no swing, no step."
const STUN_ON_ENEMY := "Loses 1 turn per stack: no swing, no step."
const STUN_ON_YOU := "Does nothing to you."
const FROZEN_NOTE := "A frozen body has 1 Health, blocks the lane, only enemies can damage it, and you can push it once for free, sliding it in any direction until something stops it."

# One side's condition clause at `stacks`, every {expr} hole resolved:
#   Marked / enemy    at 3 -> "you get 3 achievements"
#   Speed / enemy     at 3 -> "the game must be beaten in 1 hour 30 minutes or less"
#
# `any_time` IS WHEN THE GOAL IT HANGS OFF IS ANSWERED (§7.7). An enemy-side clause
# or bonus rides whatever body it lands on, and a body's goal is settled either by
# beating the game or on the spot, mid-game. Most conditions read right either way
# ("you get 3 achievements"); a few only make sense at the end of a game — "the
# game must be beaten in 3 hours", "you didn't intentionally heal" — and on an
# any-time body they asked for a promise the moment the box was ticked. Those
# sides author a second wording (`condition_any_time`, the sheet's
# `any_time "…"`) that is true at the moment the body is cleared, and the caller
# holding the body says which one it wants (GameLoop2.answered_any_time). A side
# with no second wording reads the same on both.
func condition_text(which: StringName, stacks: int, any_time: bool = false) -> String:
	var s: Dictionary = side(which)
	var text: String = String(s.get("condition", ""))
	if any_time and String(s.get("condition_any_time", "")) != "":
		text = String(s["condition_any_time"])
	return resolve(text, stacks)

# Whether `which` side words itself differently on an any-time body.
func has_any_time_wording(which: StringName) -> bool:
	return String(side(which).get("condition_any_time", "")) != ""

# One side's reward wording at `stacks` — "+2 Small Chests, +2 Bashes".
func reward_at(which: StringName, stacks: int) -> String:
	return resolve(String(side(which).get("reward_text", "")), stacks)

# One side's PENALTY wording at `stacks` — "take 3 Damage". Empty for every mode
# but `demand`, which is the only one that charges.
func penalty_at(which: StringName, stacks: int) -> String:
	return resolve(String(side(which).get("penalty_text", "")), stacks)

# The bare clause, for ANDing onto a goal. Rendered without a leading "and" so the
# caller joins it however its line reads.
func clause_text(which: StringName, stacks: int, any_time: bool = false) -> String:
	return condition_text(which, stacks, any_time)

# The bare alternative, for ORing onto a goal — the other half of what an
# `instead` side is (see GameLoop2.goal_text_for, which joins it with "or
# instead"). Same shape as clause_text, and separate from it so a caller cannot
# accidentally AND on a condition that was meant to replace the goal.
func alternative_text(which: StringName, stacks: int, any_time: bool = false) -> String:
	return condition_text(which, stacks, any_time)

# How a TICKABLE side reads as a checklist row. A `goal` is a standing objective
# and opens with "If"; a `bonus` hangs off something else and opens with "and if";
# a `demand` is not conditional at all and opens with "You must", because there is
# no version of the game where it goes unanswered — the answer is either the thing
# or the price.
#
# Either way what is at stake is part of the line: a row that pays has to
# advertise what skipping it forfeits, and a row that charges has to advertise
# what missing it costs.
func objective_text(which: StringName, stacks: int, any_time: bool = false) -> String:
	if is_trigger(which):
		var does: String = combat_line(stacks, which)
		return "Tick when %s%s" % [condition_text(which, stacks, any_time),
			(": it %s" % does) if does != "" else ""]
	if is_every_game(which):
		var gets: String = reward_at(which, stacks)
		return "Tick if %s%s" % [condition_text(which, stacks, any_time),
			(": %s" % gets) if gets != "" else ""]
	if is_demand(which):
		var owed: String = "You must %s" % condition_text(which, stacks, any_time)
		var price: String = penalty_at(which, stacks)
		return owed if price == "" else "%s, or %s" % [owed, price]
	var line: String = "%s %s" % [
		"and if" if is_bonus(which) else "If", condition_text(which, stacks, any_time)]
	var pay: String = reward_at(which, stacks)
	if pay != "":
		line += ", gain %s" % pay
	return line

# The same thing as a HOVER CARD — the model HoverCard.build draws (its art, its
# name in the colour of what it does, and the one or two lines that decide
# something). This and `tooltip_for` are the same facts at two lengths, and they
# live beside each other so they cannot drift: the card is what the run shows on
# a pip, the string is the fallback and what a plain-text caller still reads.
#
# `stacks` rides in the SUBTITLE rather than the title, because the name is what
# is being recognised and the count is what is being read after it.
# `nullified` marks a side whose effect the BODY cancels — today that is only an
# `instead` on a boss (§7.1), whose goal is the only way it comes off the board.
# Passed in rather than worked out here because a status knows nothing about who
# is wearing it, and it changes the WORDS rather than any of the facts: the pip is
# real, the stacks are real, and what is void is what it would otherwise buy.
func hover_card(which: StringName, stacks: int, nullified: bool = false,
		games: int = 0, any_time: bool = false) -> Dictionary:
	var mode: StringName = mode_for(which)
	var good: bool = is_bonus(which) or is_goal(which) or is_alternative(which) \
		or is_every_game(which)
	var sub: String = Plural.count(stacks, "stack")
	if is_capped():
		sub += " of %d" % max_stacks
	match mode:
		&"goal":
			sub = "Standing goal  ·  " + sub
		&"bonus":
			sub = "Bonus  ·  " + sub
		&"clause":
			sub = "Goal clause  ·  " + sub
		&"demand":
			sub = "Obligation  ·  " + sub
		&"instead":
			sub = "Way out  ·  " + sub
		&"trigger":
			sub = "Tick any time  ·  " + sub
		&"every_game":
			sub = "Tick every game  ·  " + sub
	# NO GAME CREDIT (the owner, 22 Nov 2026): a status is an icon now, and the
	# games it comes from are the icons you can earn for it (docs/customization.md).

	var lines: Array = []
	match mode:
		&"goal", &"bonus", &"demand", &"trigger":
			lines.append(objective_text(which, stacks, any_time))
		&"every_game":
			lines.append(objective_text(which, stacks, any_time))
			if freezes_when_beaten(which):
				lines.append(FROZEN_NOTE)
		&"clause":
			lines.append(("Every enemy's goal also needs: %s" if which == PLAYER
				else "This enemy's goal also needs: %s") % clause_text(which, stacks, any_time))
		&"instead":
			if nullified:
				lines.append("A boss comes off the board on its goal alone — "
					+ "\"%s\" does nothing here." % alternative_text(which, stacks, any_time))
			else:
				lines.append(("Every enemy's goal can be met instead by: %s"
					if which == PLAYER
					else "This enemy's goal can be met instead by: %s")
					% alternative_text(which, stacks, any_time))
		_:
			if id == &"stun":
				lines.append(STUN_ON_ENEMY if which == ENEMY else STUN_ON_YOU)
			else:
				lines.append("Does nothing on this side.")
	if _says_board_line(which):
		# A TRIGGER's combat side does nothing until its row is ticked (Poison), so
		# the card says so rather than claiming an effect not yet in force.
		lines.append(("On the board, once ticked: %s." if is_trigger(which)
			else "On the board: %s.") % combat_line(stacks, which))
	var clock: String = clock_note(games)
	if clock != "":
		lines.append(clock)

	return {
		"title": display_name,
		"subtitle": sub,
		# An `instead` reads GOLD like the payouts do: it is the one debuff clause
		# the player is glad to see, since it is a way out of a goal rather than
		# another string attached to one. Not when it is nullified, though — the
		# colour is the fastest thing on the card and it must not promise a way out
		# that this body does not offer.
		"accent": Color(1.0, 0.82, 0.30) if good and not nullified else Color(0.90, 0.26, 0.22),
		# The icon WORN for this status, else its basic one (Cosmetics.status_art).
		"art": Cosmetics.status_art(self),
		"lines": lines,
		"note": decrease_note(which),
	}

# The one line that says how this status leaves — "Loses a stack each game you
# complete it" — or "" for one that never does. Built from `decays`, which the
# sheet's Decrease column set, so the card and the tooltip quote the same rule.
func decrease_note(which: StringName) -> String:
	if decays(which):
		return "Loses a stack each game you complete it."
	# ON THE PLAYER, a status whose clock is the game (Each Game, and Bleed's and
	# Stun's board modes, which read per game at the player's end) says so: every
	# debuff lasts X games (the owner, 22 Nov 2026).
	if which == PLAYER and wears_per_game() and has_side(PLAYER):
		return "Loses a stack at the end of every game."
	return ""

# HOW A CLOCK READS, in the one place every surface takes it from
# (docs/potions-design.md §5.3). A status is usually a thing you have until you
# have worked it off; a potion's is a thing you have for a game, and the two must
# never look alike on a goal line the player is routing around. 0 = no clock.
static func clock_note(games: int) -> String:
	if games <= 0:
		return ""
	return "⏱ This game only." if games == 1 else "⏱ %d games left." % games

# The same fact as a phrase rather than a sentence, for a goal line that is
# already mid-flow ("...and the difficulty must be increased 3 times, this game
# only").
static func clock_suffix(games: int) -> String:
	if games <= 0:
		return ""
	return ", this game only" if games == 1 else ", for %d more games" % games

# The hover tooltip for one side, Slay-the-Spire style: the status's name and
# stack count, what that side DOES, and the live line at this stack. Every view
# that draws a status pip asks for this — the hero strip, the enemy strip, the
# enemy card, the HUD chip — so a status can never say one thing in one place and
# something else in another.
# BOTH SIDES, for a reader who is not on either of them — an item's keyword strip,
# a catalogue entry. A status is authored independently per side (§13.1) and the
# two are routinely opposites: Burn on YOU is an obligation that bites for 3, and
# Burn on an ENEMY is a second way to clear its goal. A card that quotes one side
# is therefore not a short version of the truth, it is the wrong half of it —
# Staff of Flame says "Apply +3 Burn to a target enemy" and the strip under it was
# explaining what Burn does to the player.
#
# One side only when the other is inert, so nothing grows a heading it doesn't
# need; both, labelled, whenever both do something.
func tooltip_both(stacks: int = 1) -> String:
	var mine: bool = has_side(PLAYER)
	var theirs: bool = has_side(ENEMY)
	if mine and not theirs:
		return tooltip_for(PLAYER, stacks)
	if theirs and not mine:
		return tooltip_for(ENEMY, stacks)
	if not mine and not theirs:
		if id == &"stun":
			return "%s %d\n%s %s" % [display_name, stacks, STUN_TEXT, STUN_ON_YOU]
		return tooltip_for(PLAYER, stacks)
	# The ENEMY side first: everything that applies a status names a target, and
	# the overwhelming majority of them are pointed at something else.
	return "On an enemy — %s\n\nOn you — %s" % [
		_side_body(ENEMY, stacks), _side_body(PLAYER, stacks)]

# `tooltip_for` minus the name-and-stacks header, so the two sides can share one.
func _side_body(which: StringName, stacks: int) -> String:
	var full: String = tooltip_for(which, stacks)
	var cut: int = full.find("\n")
	return full.substr(cut + 1) if cut >= 0 else full

func tooltip_for(which: StringName, stacks: int, nullified: bool = false,
		games: int = 0, any_time: bool = false) -> String:
	var head: String = "%s %d" % [display_name, stacks]
	if is_capped():
		head += "/%d" % max_stacks
	var body: String = ""
	match mode_for(which):
		&"goal":
			body = "Standing goal — %s" % objective_text(which, stacks, any_time)
		&"bonus":
			body = "Bonus — %s" % objective_text(which, stacks, any_time)
		&"clause":
			body = ("Every enemy's goal also needs: %s" if which == PLAYER
				else "This enemy's goal also needs: %s") % clause_text(which, stacks, any_time)
		&"demand":
			body = "Every game — %s" % objective_text(which, stacks, any_time)
		&"trigger":
			body = objective_text(which, stacks, any_time)
		&"every_game":
			body = "Every game — %s" % objective_text(which, stacks, any_time)
			if freezes_when_beaten(which):
				body += "\n%s" % FROZEN_NOTE
		&"instead":
			if nullified:
				body = "Nullified — a boss comes off the board on its goal alone, " \
					+ "so \"%s\" does nothing here." % alternative_text(which, stacks, any_time)
			else:
				body = ("Every enemy's goal can be met instead by: %s"
					if which == PLAYER
					else "This enemy's goal can be met instead by: %s") \
					% alternative_text(which, stacks, any_time)
		_:
			# STUN has no goal on either side: what it does is the board's rule
			# (GameLoop2), so its words are here (the owner, 20 Dec 2026).
			if id == &"stun":
				body = STUN_ON_ENEMY if which == ENEMY else STUN_ON_YOU
			else:
				body = "Does nothing on this side."
	var shed: String = decrease_note(which)
	if shed != "":
		body += "\n%s" % shed
	# The combat side rides the same tooltip rather than a second one: a pip is
	# one thing to the player, and "what is this doing to me" has to be answerable
	# in one hover whether the answer is a goal, a number on the board, or both.
	if _says_board_line(which):
		body += ("\nOn the board, once ticked: %s." if is_trigger(which)
			else "\nOn the board: %s.") % combat_line(stacks, which)
	elif which == PLAYER and combat_applies(ENEMY) and id != &"stun":
		body += "\nOnly affects enemies."
	# LAST LINE, and deliberately after the combat one: how long this lasts is the
	# thing about it that changes between one look and the next, which is where the
	# tile's own "⏱ 2 games left" pip sits for the same reason (§17.5).
	var clock: String = clock_note(games)
	if clock != "":
		body += "\n%s" % clock
	return "%s\n%s" % [head, body]

# --- reward effects -------------------------------------------------------

# One side's reward as EffectSystem-ready effect dicts at `stacks`. The generator
# stores each effect with its {expr} holes listed in a `scaled` sub-dict (field
# name -> expression); this evaluates them at X = stacks and returns plain dicts
# the EffectSystem applies unchanged:
#
#   {"type": "gain_chest", "choices": 1, "scaled": {"value": "X"}}   at X=2
#     -> {"type": "gain_chest", "choices": 1, "value": 2}
func reward_effects(which: StringName, stacks: int) -> Array:
	return _effects_at(which, "reward", stacks)

# The reward as the EffectSystem pays it: `reward_effects` without `freeze_body`,
# which is a fact about the row (freezes_when_beaten) rather than a payout.
func payable_reward_effects(which: StringName, stacks: int) -> Array:
	var out: Array = []
	for eff in reward_effects(which, stacks):
		if String(eff.get("type", "")) != "freeze_body":
			out.append(eff)
	return out

# The other direction: what MISSING a `demand` costs, in the same effect-dict shape
# (Burn's `take_damage 3`). Empty for every other mode, so a caller can ask any
# side what it charges and get "nothing" rather than having to check the mode
# first.
func penalty_effects(which: StringName, stacks: int) -> Array:
	return _effects_at(which, "penalty", stacks)

# One side's `field` list with every {expr} hole evaluated at X = stacks. Shared by
# the payout and the price because they are the same list of effects pointed in
# opposite directions, and a second copy of this loop would be a second place for
# `scaled` to be resolved differently.
func _effects_at(which: StringName, field: String, stacks: int) -> Array:
	var out: Array = []
	for raw in side(which).get(field, []):
		if not (raw is Dictionary):
			continue
		var eff: Dictionary = (raw as Dictionary).duplicate(true)
		var scaled: Dictionary = eff.get("scaled", {})
		eff.erase("scaled")
		for key in scaled.keys():
			eff[key] = int(round(evaluate(String(scaled[key]), stacks)))
		out.append(eff)
	return out

# --- the combat side ------------------------------------------------------

# The keys `combat_totals` reports, and what an absent one reads as. Named here
# so a caller reads a total by field rather than by remembering that a missing
# multiplier is 1.0 and a missing bonus is 0.
const COMBAT_ZERO := {
	"damage_dealt": 0, "damage_taken": 0,
	"damage_dealt_mult": 1.0, "damage_taken_mult": 1.0,
	"shield": 0, "tile_move": 0, "pierce_shields": false,
	"skip_turn": false,
	# The percent chance a body loses its turn, rolled through Luck at the turn
	# (Freeze, the owner 12 Dec 2026: 10% a stack). Additive, so two statuses
	# carrying one add up; GameLoop2 caps the roll at 100.
	"skip_chance": 0,
	# The player's own two (`player_combat`): Strength and Dexterity on you.
	"stun_dealt": 0, "shields_gained": 0,
}

# The additive fields the aggregator sums — both holders' in one list, since a
# field a side never authors simply reads 0 off it.
const COMBAT_ADD_KEYS := ["damage_dealt", "damage_taken", "shield", "tile_move",
	"stun_dealt", "shields_gained", "skip_chance"]

# Does it do anything on the board, to either holder?
func has_combat() -> bool:
	return not combat.is_empty() or not player_combat.is_empty()

# The combat side `which` carries: `player_combat` for the player, `combat` for an
# enemy. Every reader below goes through here, so the two holders can never be
# read off each other's cell.
func combat_for(which: StringName) -> Dictionary:
	return player_combat if which == PLAYER else combat

# Whether this status does anything on the board to `which` when carried.
func combat_applies(which: StringName) -> bool:
	return not combat_for(which).is_empty()

# One additive combat field at `stacks` — 0 when this status doesn't author it.
# `which` defaults to the ENEMY because nearly every caller is the board asking
# about a body; the player's reads all come through `combat_totals`.
func combat_bonus(field: StringName, stacks: int, which: StringName = ENEMY) -> int:
	var side: Dictionary = combat_for(which)
	if not side.has(field):
		return 0
	return int(round(evaluate(String(side[field]), stacks)))

# One multiplier field, 1.0 when unauthored. Flat: `stacks` is not consulted.
func combat_mult(field: StringName, which: StringName = ENEMY) -> float:
	return float(combat_for(which).get(String(field) + "_mult", 1.0))

func pierces_shields(which: StringName = ENEMY) -> bool:
	return bool(combat_for(which).get("pierce_shields", false))

# Does the holder lose its turn outright? Stun's whole combat side, and the same
# effect the board's own `stun` counter has had since Scroll of Scare Monster
# shipped — the two are read together by GameLoop2, deliberately, rather than one
# replacing the other (§13.4).
func skips_turn() -> bool:
	return bool(combat.get("skip_turn", false))

# --- recoil (Bleed) -------------------------------------------------------
#
# THE ONE COMBAT NUMBER WHOSE STACK COUNT IS NOT IN ITS EXPRESSION. `recoil` is
# authored as a flat `+1` and rolled ONCE PER STACK, so three Bleed is three coin
# flips for 1 damage each rather than one flip for 3.
#
# The curve is the reason. A single roll for X is a status that does nothing four
# games running and then takes a run; three rolls for 1 is a steady tax you can
# plan around, and a debuff the player is supposed to want to shed should bite
# little and often rather than rarely and enormously.

# Damage one roll deals. 0 when this status has no recoil damage.
func recoil_damage() -> int:
	return combat_bonus(&"recoil", 1)

# STUN one roll lays on the holder itself — Bleed since the owner, 6 Dec 2026:
# "let's have it not kill, but stun 1". Nearly every enemy has 1 Health, so a
# roll for 1 damage was a coin flip to die on its next attack; a roll for 1 Stun
# is a coin flip to lose its next turn. 0 when this status lays none.
func recoil_stun() -> int:
	return combat_bonus(&"recoil_stun", 1)

# How many rolls a holder at `stacks` makes — one each, which is the rule above.
func recoil_rolls(stacks: int) -> int:
	return maxi(0, stacks) if recoil_damage() > 0 or recoil_stun() > 0 else 0

# The percentage odds one roll bites. 100 when unauthored, which is what every
# other combat number already means: a clause with no `chance=` is certain. The
# sheet writes it beside whichever recoil the status has (`chance=` on the clause).
func recoil_chance() -> int:
	return clampi(int(combat.get("recoil_chance",
		combat.get("recoil_stun_chance", 100))), 0, 100)

# --- how a stack is worn away ---------------------------------------------

# Does a stack go when the holder ATTACKS? (`Decrease: On Trigger`.)
func wears_on_attack() -> bool:
	return wear == "attack"

# Does a stack go at the end of every turn the holder takes? (`Decrease: Each Turn`.)
func wears_per_turn() -> bool:
	return wear == "turn"

# Does a stack go at the end of every GAME, on the PLAYER? Both board modes read
# this way at the player's end of the board, because the player has neither turns
# nor attacks and the game is the unit they count in.
func wears_per_game() -> bool:
	return wear != ""

# THE aggregator: what a whole collection of statuses does in combat. `held` is
# the id -> stacks dict both holders keep (GameState.player_statuses and the
# `statuses` dict on a GameLoop2 board entry), and `which` says which side is
# asking. Bonuses sum, multipliers multiply, flags OR together.
#
# One function for both holders on purpose. The player and an enemy carry the same
# statuses through the same rules, and two aggregators would be two places for
# "does Marked pierce?" to be answered differently.
static func combat_totals(held: Dictionary, which: StringName) -> Dictionary:
	var out: Dictionary = COMBAT_ZERO.duplicate()
	for id in held.keys():
		var status: StatusData = Data.get_status(StringName(id))
		if status == null or not status.combat_applies(which):
			continue
		var stacks: int = int(held[id])
		if stacks <= 0:
			continue
		for field in COMBAT_ADD_KEYS:
			out[field] = int(out[field]) + status.combat_bonus(StringName(field), stacks, which)
		for field in ["damage_dealt_mult", "damage_taken_mult"]:
			out[field] = float(out[field]) * status.combat_mult(
				StringName(String(field).trim_suffix("_mult")), which)
		out["pierce_shields"] = bool(out["pierce_shields"]) or status.pierces_shields(which)
		# An enemy's alone: the player has no turn to lose.
		if which == ENEMY:
			out["skip_turn"] = bool(out["skip_turn"]) or status.skips_turn()
	return out

# Apply one totals dict to a raw damage number: the bonus first, then the
# multiplier, floored at 0. Both halves in one function so "does the x2 apply
# before or after the +1?" has exactly one answer wherever damage is worked out.
static func apply_damage_mods(damage: int, bonus: int, mult: float) -> int:
	return maxi(0, int(round(float(damage + bonus) * mult)))

# What the combat side DOES, in words, at `stacks` — the live line the tooltips
# carry. Built from the parsed `combat` rather than from `combat_text`, so it
# quotes the number that is actually in force instead of the sheet's bare X.
#
# `which` picks the side: the ENEMY's by default, since a body's card is the
# commonest reader; the player's tooltip and a scroll aimed at you pass PLAYER.
func combat_line(stacks: int, which: StringName = ENEMY) -> String:
	if not combat_applies(which):
		return ""
	var parts: PackedStringArray = []
	var dealt: int = combat_bonus(&"damage_dealt", stacks, which)
	if dealt > 0:
		parts.append("deals %+d damage" % dealt)
	elif dealt < 0:
		parts.append("deals %d less damage" % -dealt)
	var dealt_mult: float = combat_mult(&"damage_dealt", which)
	if not is_equal_approx(dealt_mult, 1.0):
		parts.append("deals %sx damage" % format_number(dealt_mult))
	var taken: int = combat_bonus(&"damage_taken", stacks, which)
	if taken != 0:
		parts.append("takes %+d damage" % taken)
	var taken_mult: float = combat_mult(&"damage_taken", which)
	if not is_equal_approx(taken_mult, 1.0):
		parts.append("takes %sx damage" % format_number(taken_mult))
	var shield: int = combat_bonus(&"shield", stacks, which)
	if shield != 0:
		parts.append("+%d %s" % [shield, "Shield" if shield == 1 else "Shields"])
	var move: int = combat_bonus(&"tile_move", stacks, which)
	if move != 0:
		parts.append("moves %+d %s per turn" % [move, "tile" if absi(move) == 1 else "tiles"])
	# The player's two. Said as what happens to the NEXT one, because that is
	# what the player is deciding about when they hover the pip.
	var stun_more: int = combat_bonus(&"stun_dealt", stacks, which)
	if stun_more != 0:
		parts.append("every Stun you deal lands %+d more" % stun_more)
	var shields_more: int = combat_bonus(&"shields_gained", stacks, which)
	if shields_more != 0:
		parts.append("%+d to every Shield gain from loot" % shields_more)
	if pierces_shields(which):
		parts.append("ignores Shields")
	if which == PLAYER:
		return ", ".join(parts)
	if skips_turn():
		parts.append("loses its turn")
	var skip: int = mini(100, combat_bonus(&"skip_chance", stacks, which))
	if skip > 0:
		# The authored odds, before Luck: the badge says what a stack is worth,
		# and Luck is the player's own chip to read beside it.
		parts.append("%d%% chance to lose its turn" % skip)
	var hit: int = recoil_damage()
	if hit > 0:
		# SAID AS THE ROLLS IT ACTUALLY IS, not as an average. "3 chances in 2 of 1
		# damage" is a sentence about dice a player can picture; "1.5 expected
		# damage" is one they would have to trust.
		var rolls: int = recoil_rolls(stacks)
		parts.append("when it attacks, %d%% chance to take %d damage%s" % [
			recoil_chance(), hit, _rolled(rolls)])
	var dazed: int = recoil_stun()
	if dazed > 0:
		var rolls: int = recoil_rolls(stacks)
		parts.append("when it attacks, %d%% chance to be Stunned %d%s" % [
			recoil_chance(), dazed, _rolled(rolls)])
	return ", ".join(parts)

# " (rolled N times)" past one roll: the dice as they are, not an average (the
# owner, 20 Dec 2026, in place of "1 chance of 1 Stun ... (50% each)").
static func _rolled(rolls: int) -> String:
	return " (rolled %d times)" % rolls if rolls > 1 else ""

# --- the {expr} mini-language --------------------------------------------

# Substitutes every hole in `text` at X = `stacks`. Two kinds:
#
#   {expr[:format]}     an arithmetic expression over X. With no format it is a
#                       plain number, read-ready: whole values lose their decimal
#                       tail ("2", not "2.0"). With `:hours` it renders as a
#                       DURATION — "1 hour 30 minutes" — because a time window is
#                       something the player has to hold against a clock, and
#                       "1.5 hours" is arithmetic they'd have to do themselves.
#                       With `:chests` it renders a count of chest POINTS as the
#                       chests it buys (§8.2) — "1 Large Chest" at 3, "1 Huge
#                       Chest and 1 Small Chest" at 5 — because the point count
#                       is an implementation detail and the chests are the promise.
#   [singular|plural]   agrees in number with the {expr} most recently resolved,
#                       so "+{X} [Small Chest|Small Chests]" reads correctly at
#                       every stack count instead of picking one and being wrong
#                       at the other. Before any number has been seen it takes the
#                       plural, which is the reading a bare noun wants.
func resolve(text: String, stacks: int) -> String:
	if text == "" or not (text.contains("{") or text.contains("[")):
		return text
	var out: String = ""
	var rest: String = text
	var last_value: float = INF   # nothing counted yet
	while true:
		var open_at: int = _first_hole(rest)
		if open_at < 0:
			out += rest
			break
		var is_expr: bool = rest[open_at] == "{"
		var close_at: int = rest.find("}" if is_expr else "]", open_at)
		if close_at < 0:
			out += rest
			break
		out += rest.substr(0, open_at)
		var body: String = rest.substr(open_at + 1, close_at - open_at - 1)
		if is_expr:
			var fmt: String = ""
			var colon: int = body.rfind(":")
			if colon >= 0:
				fmt = body.substr(colon + 1).strip_edges().to_lower()
				body = body.substr(0, colon)
			last_value = evaluate(body, stacks)
			match fmt:
				"hours":
					out += format_hours(last_value)
				"chests":
					out += Data.chest_reward_text(int(round(last_value)))
				_:
					out += format_number(last_value)
		else:
			var forms: PackedStringArray = body.split("|")
			var singular: bool = forms.size() > 1 and is_equal_approx(last_value, 1.0)
			out += forms[0] if singular else forms[forms.size() - 1]
		rest = rest.substr(close_at + 1)
	return out

# The first `{` or `[` in `text`, whichever comes first; -1 when neither is there.
func _first_hole(text: String) -> int:
	var brace: int = text.find("{")
	var bracket: int = text.find("[")
	if brace < 0:
		return bracket
	if bracket < 0:
		return brace
	return mini(brace, bracket)

# One arithmetic expression over X, via Godot's own Expression parser — so a status
# can scale on whatever curve the sheet feels like without the engine knowing the
# shapes in advance. The generator has already rewritten the sheet's `a^b` into
# `pow(a, b)`. A malformed expression warns and reads as the raw stack count rather
# than taking the run down.
func evaluate(expr: String, stacks: int) -> float:
	var e := Expression.new()
	if e.parse(expr.strip_edges(), ["X"]) != OK:
		push_warning("StatusData %s: cannot parse '%s' (%s)" % [id, expr, e.get_error_text()])
		return float(stacks)
	var value: Variant = e.execute([stacks], null, false)
	if e.has_execute_failed():
		push_warning("StatusData %s: cannot evaluate '%s'" % [id, expr])
		return float(stacks)
	if value is float or value is int:
		return float(value)
	return float(stacks)

# 2.0 -> "2", 1.5 -> "1.5", 1.125 -> "1.125". Trailing zeros are noise on a
# checklist row, and "beaten in 2.000000 hours" reads as a bug.
static func format_number(v: float) -> String:
	if is_equal_approx(v, round(v)):
		return str(int(round(v)))
	var s: String = "%.4f" % v
	while s.ends_with("0"):
		s = s.substr(0, s.length() - 1)
	if s.ends_with("."):
		s = s.substr(0, s.length() - 1)
	return s

# A count of HOURS as a duration the player can hold against a clock:
#   3      -> "3 hours"
#   1.5    -> "1 hour 30 minutes"
#   1.125  -> "1 hour 8 minutes"   (67.5 min, rounded to the minute)
#   0.75   -> "45 minutes"
# Rounded to the nearest minute, because no honour-system timer is finer than that
# and "1 hour 7.5 minutes" invites a precision the report step doesn't have.
static func format_hours(hours: float) -> String:
	var total: int = int(round(hours * 60.0))
	if total <= 0:
		return "0 minutes"
	var h: int = total / 60
	var m: int = total % 60
	var parts: PackedStringArray = []
	if h > 0:
		parts.append("%d %s" % [h, "hour" if h == 1 else "hours"])
	if m > 0:
		parts.append("%d %s" % [m, "minute" if m == 1 else "minutes"])
	return " ".join(parts)
