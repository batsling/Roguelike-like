class_name HowToPlayText
extends RefCounted

# The written manual — every word of it, as data. `HowToPlayScreen` draws this
# and knows nothing about what it says; this file says it and knows nothing
# about how it looks.
#
# WHY IT IS WRITTEN LIKE THIS
#
# The research on written instruction (Carroll's minimalist / "minimal manual"
# work, and the same advice that turns up in every tutorial-design piece) lands
# on four things, and this manual is shaped by them:
#
#   1. TASK ORDER, NOT SYSTEM ORDER. Chapters run in the order a player meets
#      the thing, not in the order the spec documents it. Chapter 1 is one whole
#      run from the menu to the win, because a player's first question is never
#      "what is a status" — it is "what do I do".
#   2. WHAT, THEN HOW, THEN WHY. Every mechanic gets named, then operated, then
#      justified. The justification goes LAST and is skippable; the operation
#      never is.
#   3. MODULAR AND SELF-CONTAINED. Each chapter is a page you can open on its own
#      without having read the one before it. This costs some repetition and is
#      worth it: nobody reads a manual front to back, they open it at the bit
#      they are stuck on.
#   4. ERROR RECOGNITION AND RECOVERY IS ITS OWN CHAPTER. "When it goes wrong"
#      (§11) exists because minimalist instruction is explicit that documenting
#      the recovery path matters more than documenting the happy path — the happy
#      path is the one people can work out for themselves.
#
# The one deliberate departure: text is doing more work here than a tutorial
# would normally give it. That is the right call for THIS game — the mechanics
# are strategy-game mechanics (a routing puzzle over a graph, a pressure ladder,
# a stack that compounds) and those are the ones players cannot reverse-engineer
# from watching. The parts of the game that ARE self-teaching — click a card, it
# opens; press Report, it asks — are given a line each and no more.
#
# NUMBERS COME FROM THE CODE. Every figure below is read off the constant that
# actually governs it, so a balance change cannot leave the manual quietly lying.
# If you are about to type a number in here, find the constant instead.

# --- block kinds the screen knows how to draw ------------------------------
#
#   {"k": "p",    "t": "..."}                    a paragraph
#   {"k": "b",    "t": "..."}                    a bullet
#   {"k": "h",    "t": "..."}                    a sub-heading inside a chapter
#   {"k": "kv",   "t": "term", "v": "meaning"}   a definition row
#   {"k": "note", "t": "..."}                    a called-out aside
#   {"k": "step", "t": "...", "n": 1}            a numbered step
#   {"k": "row",  "c": ["a", "b"], "head": bool} a table row

const Camp := preload("res://scripts/runtime/Camp.gd")

static func _p(t: String) -> Dictionary: return {"k": "p", "t": t}
static func _b(t: String) -> Dictionary: return {"k": "b", "t": t}
static func _h(t: String) -> Dictionary: return {"k": "h", "t": t}
static func _kv(t: String, v: String) -> Dictionary: return {"k": "kv", "t": t, "v": v}
static func _note(t: String) -> Dictionary: return {"k": "note", "t": t}
static func _step(n: int, t: String) -> Dictionary: return {"k": "step", "n": n, "t": t}
static func _row(c: Array, head: bool = false) -> Dictionary:
	return {"k": "row", "c": c, "head": head}


# Every chapter, in reading order. Each is
# {id, title, icon, blurb, blocks} — `blurb` is the one line the main menu's
# contents panel shows under the title.
static func chapters() -> Array:
	return [
		_ch_start(), _ch_players(), _ch_choosing(), _ch_playing(), _ch_enemies(),
		_ch_board(), _ch_health(), _ch_verbs(), _ch_gold(), _ch_events(), _ch_pack(),
		_ch_bosses(), _ch_fractures(), _ch_wrong(), _ch_screen(),
	]


# ---------------------------------------------------------------------------
# 1. Start here
# ---------------------------------------------------------------------------

static func _ch_start() -> Dictionary:
	return {
		"id": &"start", "icon": "▶", "title": "Start here",
		"blurb": "The whole game in one page.",
		"blocks": [
			_p("The dungeon is your backlog. Every room on the map is a real "
				+ "roguelike that really exists, and the way you fight through a "
				+ "room is to go away, open that game, and play it. This app is "
				+ "the Dungeon Master: it decides what you have to do in there, "
				+ "and it takes your word for whether you did it."),
			_p("There is no combat here to play. The combat is Hades."),
			_h("One run, start to finish"),
			_step(1, "Pick a player, then a character. The player decides the "
				+ "run's extra rules and its Fracture; the character sets your "
				+ "Health, your gold, what you start carrying and your level-up "
				+ "challenge."),
			_step(2, "Pick where you start. You are offered three games, and the "
				+ "one you take is the run's first game — not a free move. The "
				+ "Amulet is named on this panel, and every card says how many "
				+ "games away it is, so you are choosing a road knowing where it "
				+ "ends."),
			_step(3, "The game you took has TWO ENEMIES walking onto the board, and "
				+ "each enemy is a GOAL: something to do inside the real game. Beat "
				+ "a boss without healing. Descend ten floors. Win in one deck "
				+ "cycle. Beating the game answers for neither of them — each goal "
				+ "is its own."),
			_step(4, "Go and play it. Actually play it — this is the part that "
				+ "takes an evening, and it is the whole point."),
			_step(5, "Come back and press Completed Game, and tick whichever "
				+ "goals you actually did on the way. Nobody is checking. That is "
				+ "the honour system and it is load-bearing."),
			_step(6, "A goal you ticked: that enemy dies, drops a piece of loot on "
				+ "the board, pays a gold, and makes the chest waiting on the "
				+ "reward screen bigger. One you left unticked: it survives, "
				+ "follows you, walks a column closer for every run you lose, and "
				+ "hits you on every lost run once it reaches the front."),
			_p("Two rows on that list do not behave like a plain tick box. A goal "
				+ "that COUNTS something — Defeat 3 bugs — is a + button with a "
				+ "running total beside it instead, and only the press that "
				+ "reaches the number resolves anything; − takes a misclick back, "
				+ "and the tally follows the enemy into later games, so the three "
				+ "need not all be in one. A goal that says Beat a game without "
				+ "something waits for the game to be beaten: tick it whenever, "
				+ "but nothing happens until you hand the game in, and reporting "
				+ "a loss drops the claim."),
			_step(7, "You are offered a new set of games, connected to where you "
				+ "stand. Choose one. Go to 3."),
			_p("The run ends when you reach and clear the AMULET game — that is "
				+ "the win — or when your Health hits zero."),
			_h("What makes it a game rather than a list"),
			_p("Three things, and they are the three chapters after this one."),
			_b("The map is the real influence graph of the genre. Rogue connects "
				+ "to NetHack connects to Spelunky. You can only travel along "
				+ "edges that are actually there, so where you can go next is "
				+ "decided by what you just played."),
			_b("Enemies you did not beat do not go away. They pile up, they all "
				+ "hit you, and they keep hitting until you go back and finish their "
				+ "goals — and losing at a game without putting anything down "
				+ "brings MORE of them. A run does not kill you; a backlog does."),
			_b("The closer you get to the Amulet, the faster everything chasing "
				+ "you moves. Rushing the win and taking the long way are both "
				+ "real strategies, and which one is right depends on what is on "
				+ "your tail."),
			_note("You never have to finish a game in one sitting, and the app "
				+ "does not care how long you take. Save the run and close it. It "
				+ "will be here when the game is."),
		],
	}


# ---------------------------------------------------------------------------
# 2. Choosing where to go
# ---------------------------------------------------------------------------

static func _ch_choosing() -> Dictionary:
	return {
		"id": &"choosing", "icon": "🗺", "title": "Choosing where to go",
		"blurb": "The offering, the card, and the route to the Amulet.",
		"blocks": [
			_p("After every game you are shown an OFFERING: a few games, drawn "
				+ "from the games connected to the one you are standing on. This "
				+ "is the only decision the app actually asks you to make, so it "
				+ "is the one with everything behind it."),
			_p("The offering is the OPTIMAL PATH, a window that opens over the "
				+ "page by itself: the offered games, best first, beside the map "
				+ "of the road each one leaves you. Your checklist is behind it as "
				+ "always. Close (or Hide) puts it away; → Optimal Path brings it "
				+ "back."),
			_h("Click a game twice, do not just take it"),
			_p("Clicking a game in the list draws ITS road on the map. Clicking "
				+ "the one already drawn OPENS it, and ▶ Travel takes it. Clicking "
				+ "a game's box on the map opens a card beside it. Everything you "
				+ "need is inside."),
			_kv("The route", "The optimal path from that game to the Amulet, drawn "
				+ "as the real ladder — so you can see what taking this card does "
				+ "to the road, not just where it puts you."),
			_kv("The enemy", "Who is waiting there, and the exact goal you would "
				+ "be playing for, written out with any clauses your own statuses "
				+ "add to it — plus a line saying how many bodies walk on: two, or "
				+ "the Amulet's boss alone."),
			_kv("The shields", "How many Temporary Shields that game hands you — "
				+ "one hit stopped each. See §3."),
			_kv("The pace", "What taking it does to how fast the board moves — "
				+ "speeds up, slows down, or no change."),
			_kv("Connections", "How many games it opens onto, how many of those "
				+ "still owe you an event, and how many have a shop you opened."),
			_kv("Your record", "Whether you have beaten it before, in this run and "
				+ "in your life."),
			_h("The route badge"),
			_kv("★ OPTIMAL — N steps left", "This card is on a shortest path to "
				+ "the Amulet. Taking it spends a game and buys a step."),
			_kv("↩ Detour +N", "This card is off the shortest path. It costs you N "
				+ "extra games to come back from."),
			_kv("⛔ No route", "Bashing has cut every road from this card to "
				+ "the Amulet. A bashed game is never offered again, so it is never "
				+ "a way through: the badge, the steps on each card and the Optimal "
				+ "Path count only games still standing."),
			_kv("🏆 THE AMULET", "This is the game the run is a search for. Beat "
				+ "the game and the run is won, whether or not its boss went down."),
			_h("Pressure: why the long way is a real option"),
			_p("Only one thing moves the board: a run you LOSE, one turn each. "
				+ "Handing a game in moves nobody. What the end of a game does "
				+ "instead is FILL the board — new enemies walk on at the back, and "
				+ "how many is read off how close you are to the Amulet:"),
			_row(["Hops to the Amulet", "Enemies per game", "Band"], true),
			_row(["%d or more" % RunDifficulty.FAR_HOPS,
				"%d" % RunDifficulty.SPAWN_FAR, "Distant"]),
			_row(["%d – %d" % [RunDifficulty.MID_HOPS, RunDifficulty.FAR_HOPS - 1],
				"%d" % RunDifficulty.SPAWN_MID, "Closing"]),
			_row(["%d or fewer" % (RunDifficulty.MID_HOPS - 1),
				"%d" % RunDifficulty.SPAWN_NEAR, "Doorstep"]),
			_note("These hops are the route badge's: a bashed game is not a way "
				+ "through. Bash a game on the shortest road and the road gets longer, "
				+ "so the pressure eases with it."),
			_p("This is the whole reason routing is a decision. Route wide and the "
				+ "board fills slowly; run at the Amulet and every game you finish "
				+ "puts more on it, shoving the ones already there closer when the "
				+ "back is full. Neither is correct in general — what decides it is "
				+ "how full your board already is."),
			_note("Taking the Amulet card itself carries no pace warning. There is "
				+ "no next game for the enemies to act in — you have either won or "
				+ "you have not."),
		],
	}


# ---------------------------------------------------------------------------
# 3. Playing the game
# ---------------------------------------------------------------------------

static func _ch_playing() -> Dictionary:
	return {
		"id": &"playing", "icon": "🎮", "title": "Playing the game",
		"blurb": "Shields, lost runs, the checklist, getting out, and making camp.",
		"blocks": [
			_p("You have chosen a game. The app now does nothing until you come "
				+ "back — go and play. What follows is what the screen is for "
				+ "while you are away and when you return."),
			_h("Shields are hits you do not take"),
			_p("A SHIELD stops ONE INSTANCE of damage — the whole of it, however "
				+ "big. A 3-damage swing breaks one shield and lands for nothing; so "
				+ "does a 1-damage one. They are drawn as pips over your character."),
			_p("There are two kinds, and the only difference is whether they "
				+ "survive the game:"),
			_kv("%ss" % GameState.TEMP_SHIELD_NAME,
				"What selecting a game hands you. They EXPIRE when you report it — "
				+ "they are that game's armour and nobody else's."),
			_kv("%ss" % GameState.SHIELD_NAME,
				"Gained off the board (a pill, a relic). They STAY until something "
				+ "breaks one, so they are worth carrying toward a game you expect "
				+ "to hurt."),
			_kv("Any game grants", "%d %ss" % [GameLoop2.SHIELDS_PER_GAME,
				GameState.TEMP_SHIELD_NAME]),
			_kv("A Traditional roguelike", "%d — the long haul gets more"
				% GameLoop2.SHIELDS_TRADITIONAL),
			_p("A hit breaks a Temporary Shield first, every time. They are the "
				+ "ones about to expire anyway, so spending the pool that survives "
				+ "while one of them is still standing would be the wrong way round."),
			_h("Losing a run gives the enemies a turn"),
			_p("A roguelike is not beaten in one sitting, and you will lose runs of "
				+ "it. Every time you do, you tick the attempt tracker yourself, "
				+ "and each tick hands the enemies A TURN: the front line swings "
				+ "and everything behind it walks a column closer. Nothing else "
				+ "moves the board — handing a game in does not."),
			_p("It costs you no shields of either kind. There is no limit on how "
				+ "many times you may fail at a game — what there is, is a board "
				+ "that is one turn closer every time you do, and a pool that is "
				+ "one shield smaller each time a swing gets through."),
			_p("So a game you clear first try never lets the stack move at all. A "
				+ "game that fights back walks it into your face and then makes you "
				+ "report from there. That is the tension the whole run is built "
				+ "on: your Health is only ever in danger when you are already "
				+ "having a bad time."),
			_note("There is no undo on the tracker. A tick hands the enemies a "
				+ "turn and the turn stands — press it when you have actually "
				+ "lost a run, not to see what happens.")
			,
			_h("The checklist"),
			_p("The left column is everything you are trying to do inside the real "
				+ "game, in one list:"),
			_b("Every follower's outstanding goal — old goals can be cleared at "
				+ "any time, in any game, and doing so kills that follower exactly "
				+ "as if you had beaten it on time."),
			_b("Your character's level-up challenge, which is a fresh chance every "
				+ "single game."),
			_b("Any standing objectives your statuses have added."),
			_p("Hover a row and the body it belongs to lights up on the board. "
				+ "Hover a body and its row lights up. They are the same fact "
				+ "written twice."),
			_h("A tick happens NOW"),
			_p("Tick a row the moment you do the thing. It asks you to confirm, "
				+ "and then it RESOLVES — mid-game, while you are still playing. "
				+ "The enemy dies and drops its loot onto the board. The reward "
				+ "is paid. The level is taken."),
			_p("You do not have to finish the game first, and losing runs does "
				+ "not stop you: a goal you cleared in the first hour is worth "
				+ "something for the rest of the evening rather than sitting there "
				+ "waiting for you to press a button."),
			_note("There are no take-backs. The confirm is the safeguard — an "
				+ "enemy that is already dead cannot be un-killed."),
			_h("Reporting"),
			_p("Press Completed Game when you are done with the game — done, not "
				+ "necessarily victorious. Two different things are being claimed, "
				+ "and they are claimed separately:"),
			_kv("The button", "Says you played and finished the real game. That is "
				+ "what counts it as beaten, pays the return-trip Dash, and wins "
				+ "the run at the Amulet."),
			_kv("The tick boxes", "One per enemy on the board — including whatever "
				+ "walked on when you took this game. Ticking one says you did that "
				+ "enemy's goal, and doing that is what kills it. They are answered "
				+ "as you go, though, so by the time you press the button they are "
				+ "usually all settled."),
			_p("So you can finish a game and leave everything on the board still "
				+ "following you, or clear three old goals during a game you never "
				+ "finished. Neither is a failure state; an unticked enemy is a "
				+ "debt."),
			_note("Nothing on the board belongs to the game you are playing. What "
				+ "walked on with it is a follower like every other body from the "
				+ "moment it lands — you can bomb it, push it, or leave its goal "
				+ "for three games and clear it later."),
			_h("Escaping"),
			_p(("If a game is going nowhere you can leave it — once you have LOST "
				+ "%d RUNS of it, or just %d of a Traditional roguelike, where one "
				+ "run can be a whole evening. The count starts again at every game "
				+ "you land on, so escape is for the game you have tried and cannot "
				+ "beat, not for the one you would rather not try.") % [
				GameLoop2.ESCAPE_AFTER_LOST_RUNS,
				GameLoop2.ESCAPE_AFTER_LOST_RUNS_TRADITIONAL]),
			_p("Walking out ends the game, so the board fills behind you. If you "
				+ "put a body down to its goal here, it costs exactly what handing "
				+ "the game in would; if you put nothing down, it costs one more "
				+ "and never fewer than %d. Either way there is no chest. The "
				% GameLoop2.ESCAPE_MIN_BODIES + "enemy comes with you, alive and "
				+ "following: escape answers the goal with a no, it does not "
				+ "delete the question."),
			_h("Ending a session: make camp"),
			_p(("A run lasts more than one sitting, so end each one by making camp. "
				+ "When you leave the run (Exit, or Main menu) having beaten a game "
				+ "since your last camp, you are offered Make camp first — even with "
				+ "a game still in play. It offers two cards and you take one. REST "
				+ "is always there: +%d Health. The other is dealt from one of the "
				+ "games you beat since the last camp, by its type — a Traditional "
				+ "game lets you identify a piece of loot, a Deckbuilder hands you a "
				+ "random card, a Strategy game puts %d charges into something you "
				+ "carry, and an Action game gives you %d Shield that stays. Taking "
				+ "a card saves the run and returns you to the main menu. Going back "
				+ "to the run instead keeps the same two cards for the next time you "
				+ "leave.") % [Camp.REST_HEAL, Camp.CHARGE_AMOUNT,
				Camp.SHIELD_GAIN]),
			_note("★ Rate is always optional: it is on the card a game opens and "
				+ "on the screen a game ends on. Score a game "
				+ "out of ten and write a note; it feeds the Tier List, which is "
				+ "yours across every run and is not a game mechanic at all."),
		],
	}


# ---------------------------------------------------------------------------
# 4. Enemies are goals
# ---------------------------------------------------------------------------

static func _ch_enemies() -> Dictionary:
	return {
		"id": &"enemies", "icon": "☠", "title": "Enemies are goals",
		"blurb": "What they want, what they do if you refuse.",
		"blocks": [
			_p("An enemy is rolled from a pool matched to the game's type and the "
				+ "run's current difficulty. The enemy IS its goal. Killing it and "
				+ "doing the goal are the same act."),
			_h("What a game stands up"),
			_p("Every game puts TWO bodies on the board — its own enemy and a "
				+ "second rolled from the same pool. The Amulet stands ONE: a boss "
				+ "of the run's current tier, alone. The card says how many; which "
				+ "ones is rolled on arrival."),
			_b("Neither of the two is a companion to the other. Both carry their "
				+ "own goal, both are ordinary followers from the moment they land, "
				+ "and beating the game answers for neither of them on its own."),
			_b("So a missed goal costs you two followers rather than one, and both "
				+ "lots of loot and gold are still there to be collected whenever "
				+ "you get round to their goals."),
			_b("Scramble rerolls the pair. Both arrived with the game you "
				+ "rejected, so both leave with it."),
			_h("The three kinds of goal"),
			_kv("Bounty", "Defeat a specific thing in the real game. Defeat an "
				+ "enemy that splits. Defeat something that is an alien."),
			_kv("Restriction", "A rule you impose on your own play. Beat a game "
				+ "without using magic. Most of these are settled by FINISHING "
				+ "the game — their box waits for the report rather than "
				+ "resolving the moment you tick it."),
			_kv("Discovery", "See something happen. Witness an enemy kill itself."),
			_p("Your own statuses can bolt extra clauses onto a goal, and a boss's "
				+ "goal is a tighter version of an ordinary one — beat the true "
				+ "ending rather than just the ending. The card always shows the "
				+ "goal as it would actually be played, clauses included, so what "
				+ "you read is what you owe."),
			_h("What happens when you do not do it"),
			_p("The enemy does not vanish and it does not stay put. It follows you."),
			_b("It has been standing on the board since the moment you chose its "
				+ "game, at the back edge."),
			_b("It closes one column every TURN the board takes — one for every "
				+ "run you lose, and nothing else. Crossing the board takes it a "
				+ "while; that is your grace period, and it is a distance rather "
				+ "than a rule. Hover or click it for the count in lost runs."),
			_b("Once it reaches the front it strikes on every one of those turns, "
				+ "for its damage, until its goal is met."),
			_b("An ordinary enemy hits for 1 to 4; a boss for 3 to 9. A shield "
				+ "stops the whole swing if you have one; otherwise it all comes "
				+ "off Health."),
			_p("Followers stack. Two followers in reach is two hits every lost run; "
				+ "five is five. This is how runs actually end."),
			_h("Every game that ends brings more of them"),
			_p("When a game ends — handed in or escaped — fresh bodies walk on at "
				+ "the back, rolled for the game you were playing. How many is read "
				+ "off the distance to the Amulet, not the difficulty:"),
			_row(["Hops to the Amulet", "Bodies"], true),
			_row(["%d or more" % RunDifficulty.FAR_HOPS, "%d" % RunDifficulty.SPAWN_FAR]),
			_row(["%d – %d" % [RunDifficulty.MID_HOPS, RunDifficulty.FAR_HOPS - 1],
				"%d" % RunDifficulty.SPAWN_MID]),
			_row(["%d or fewer" % (RunDifficulty.MID_HOPS - 1),
				"%d" % RunDifficulty.SPAWN_NEAR]),
			_b("+1 if you did not beat a single body's goal during the game. A "
				+ "bomb, a wand or a mine killing one does not count — only a goal "
				+ "you beat does."),
			_b("Escaping with nothing down adds that 1 too and never costs fewer "
				+ "than %d; escaping after a goal you beat costs the same as handing "
				% GameLoop2.ESCAPE_MIN_BODIES + "the game in."),
			_b("Nothing walks on at the Amulet, and nothing when a teleport pulls "
				+ "you out."),
			_b("A lane packed at the back gets SHOVED forward to make room — the "
				+ "whole line steps a column closer, and nobody takes a turn. The "
				+ "newcomer picks the lane that needs the least shoving. When no lane "
				+ "can go forward, the body in its way steps one lane up or down "
				+ "instead, if there is a free cell. A spawner that never attacks is "
				+ "never shoved forward, only aside."),
			_b("When nothing can move at all, the newcomer shoves its lane INTO "
				+ "YOU and the front body hits. Shields stop those hits — a game's "
				+ "own Temporary Shields still stand for the pushes its end brings, "
				+ "and expire after. Hover Completed Game or Lost a run to see who "
				+ "that press would push into you: they are outlined in RED."),
			_b("The strip on top of the board says the price before you pay it: "
				+ "+N when this game ends, or none, and why."),
			_h("Difficulty up"),
			_p(("Every %s spawn — a node's enemies arriving, or a game's end "
				+ "standing some up — is a DIFFICULTY UP: the tier steps, the board "
				+ "grows, and a boss walks on. The strip counts down to it.")
				% RunDifficulty.games_per_tier_ordinal()),
			_h("Old goals never expire"),
			_p("A follower's goal can be fulfilled during ANY later game. Do it "
				+ "and the follower dies right there, drops its loot and pays its "
				+ "gold, exactly as though you had beaten it on time."),
			_p("This is the single most useful thing to know. Three followers with "
				+ "goals like defeat an enemy that splits are three goals you can "
				+ "clear in one evening inside one unrelated game, if that game "
				+ "happens to have splitting enemies in it. Read your checklist "
				+ "before you pick where to go — sometimes the right card is the "
				+ "one that lets you pay off two old debts at once."),
			_note("A follower too tough to fall to one goal (2 Health, or a shield) "
				+ "takes the hit, stays standing, and is STUNNED for two turns — "
				+ "two lost runs where it neither strikes nor steps."),
			_h("Other ways to be rid of one"),
			_b("A BOMB kills a normal enemy outright — they have 1 Health. No loot, "
				+ "no gold and no chest points, though: a bomb is an escape from a "
				+ "goal, not a way to farm one."),
			_h("What a body is worth"),
			_p("Two things, and they arrive at different moments. The LOOT drops "
				+ "on the square it died in, straight away, yours whatever the "
				+ "evening does afterwards. The RELICS are banked as chest points "
				+ "and paid on the reward screen — but only if you BEAT the game."),
			_p("Beating a game is worth one point on its own: a Small chest even "
				+ "if nothing was standing. Every body you clear makes that same "
				+ "chest bigger, by its own tier."),
			_row(["Body defeated", "Chest points"], true),
			_row(["Low", "+1"]),
			_row(["Medium", "+2"]),
			_row(["High", "+3"]),
			_row(["Insane", "+4"]),
			_p("Points climb the chest ladder — 1 Small, 2 Medium, 3 Large, 4 Huge "
				+ "— and past a Huge they split into a second chest rather than "
				+ "running off the end. Three High bodies on a game you beat is ten "
				+ "points: two Huge chests and a Medium."),
			_p("Every chest also holds gold, one per rung: a Small 1, a Medium 2, "
				+ "a Large 3, a Huge 4. It is paid as the chest opens, whether or not "
				+ "you take anything out of it."),
			_p("A chest is a piece of loot. It lies on the reward screen's table "
				+ "with the loot the bodies dropped: press Open to choose a relic "
				+ "now, or drag it into your pack and open it whenever you like. A "
				+ "chest left on the table is lost with the rest."),
			_p("The reward screen opens on the game you just played: how it went, "
				+ "the XP it and your character earned, and what each part of it "
				+ "was for. Continue goes on to your inventory and the table."),
			_p("XP lands as you earn it: tick a goal mid-game and the game's and "
				+ "your character's rank bars slide up in the bottom-right corner "
				+ "and fill. A bar that reaches a new rank says RANK UP."),
			_p("Every rank unlocks something: a Roguelike Radio song, a title "
				+ "letter, or a look (a costume, an icon or a hat). It is yours the "
				+ "moment the rank lands, but what it is stays a secret until the "
				+ "game is over: the summary page then offers Rank-up rewards, a "
				+ "wheel for each one, which you spin with a click or by dragging it "
				+ "round and letting go. Skip shows them all at once, and Skip on the "
				+ "summary goes straight on with each one announced as you go. Once "
				+ "it lands you can play the song, wear the costume or hat, or use "
				+ "the icon right there."),
			_p("Under the board, \"Beat it:\" shows what beating the game would pay "
				+ "right now — its chests and the loot on the board."),
			_note("Bosses are not in that pool. A boss drops a chest of its own, "
				+ "on its own terms, and it is paid whether or not the game went "
				+ "your way."),
			_b("A BOSS takes no bomb damage at all and can only be removed by its "
				+ "goal."),
			_b("You cannot outrun anything. Moving to another game never drops a "
				+ "follower, and a Dash does not shake one off."),
		],
	}


# ---------------------------------------------------------------------------
# 5. The board
# ---------------------------------------------------------------------------

static func _ch_board() -> Dictionary:
	return {
		"id": &"board", "icon": "▦", "title": "The board",
		"blurb": "Where the enemies you owe are standing, and how close.",
		"blocks": [
			_p("The right-hand column is a grid with you on the left and the "
				+ "enemies on it. Columns are distance — column 1 is in your face, "
				+ "the last column is the far edge. Rows are lanes."),
			_p(("It starts at %dx%d. Every step up the difficulty ladder adds a "
				+ "column AND a row, so the board grows as the run gets harder: "
				+ "the tier that makes the enemies heavier also gives you more "
				+ "ground to lose before they arrive.")
				% [GameLoop2.BASE_GRID_COLS, GameLoop2.BASE_GRID_ROWS]),
			_h("What a body does"),
			_kv("Spawn", "It walks on at the back column — the moment you choose "
				+ "its game, or as a game ends. Its lane is picked at random from "
				+ "the ones it could actually reach you down; with every lane full "
				+ "at the back, it shoves the least-packed one forward instead."),
			_kv("Advance", "Each turn, anything not striking closes one column."),
			_kv("Strike", "It attacks the moment ANY of its cells is in column 1."),
			_p("Turns come from one place: every run you LOSE at the game you are "
				+ "playing gives the board one, straight away. Handing the game in "
				+ "gives it none. So a body's column is its countdown — hover it or "
				+ "click it to have that said in words."),
			_h("Size is a real thing"),
			_p("Enemies are not all one cell. A body two cells wide reaches the "
				+ "front line in fewer games, because its leading edge starts "
				+ "closer. A body two cells tall plugs two lanes."),
			_p("An enemy occupies every solid cell of its shape and only moves "
				+ "when the whole shape can. So a big body is a wall: it jams the "
				+ "lanes behind it and anything queued up stalls until it moves or "
				+ "dies. Odd shapes have real gaps in them, and another body can "
				+ "stand in the notch."),
			_p("Each body carries what it does on the next game you report — ×2 "
				+ "for two swings, in 2 for two games of walking left. Read that "
				+ "number, not the column it is standing in."),
			_h("The two things you can do to the board"),
			_kv("✸ Bomb", "1 damage. Kills a normal enemy, does nothing to a boss "
				+ "except spend the charge. Arm the verb, then click the SQUARE "
				+ "you want it on — every square lights up, bodies and bare "
				+ "ground alike, and the CLICK is what spends the charge. Bare "
				+ "ground is worth bombing once the pack has made a blast leave "
				+ "something behind or reach past its own square."),
			_kv("➠ Push", "Shove a follower one cell. Arm the verb, click the "
				+ "body, then press one of the arrows that appear. Nothing is "
				+ "spent until you press an arrow."),
			_note("Both verbs are armed first and aimed second, and arming either "
				+ "puts the other away. Cancel costs nothing."),
			_p("Pushing BACK buys a game. Pushing UP or DOWN changes its lane, "
				+ "which is the one move enemies can never make for themselves — "
				+ "so it is how you unplug a jammed lane, or plug a clear one. "
				+ "Forward is legal too, and that is your business."),
			_note("Clicking any body opens its card: its goal, its damage, its "
				+ "tier, and the verbs aimed at it."),
			_h("✦ Loot on the floor"),
			_p("A body you clear drops a piece of loot on the square it died in — "
				+ "a scroll, a pill or a potion, drawn as itself so you can see "
				+ "what it is from across the board — and it lies there for the "
				+ "rest of the game."),
			_p("DRAG IT to pick it up. Your pack appears beside the board while "
				+ "you are holding a piece, and goes away when you let go: drop it "
				+ "in a slot to carry it, or on the bin to destroy it. Clicking "
				+ "does nothing — hover it instead to read what it is."),
			_note("Pack full? Drop the piece onto one you are already carrying and "
				+ "the two TRADE: the new one goes in your pack and the old one "
				+ "lands on the square you took it from. Nothing is lost either "
				+ "way."),
			_p("A body walking onto a piece SHOVES it: to the nearest free "
				+ "square, and away from you when it has the choice. A board with "
				+ "no room left pushes it off the field."),
			_p("PUT ONE DOWN by dragging it out of your pack onto a free square. "
				+ "A piece on the floor is not on you — nothing it does works while "
				+ "it lies there — but it is not destroyed either, and you can pick "
				+ "it back up."),
			_note("The floor lasts until you report the game. Whatever is still "
				+ "lying there is put on the reward screen's table with the rest "
				+ "of the loot — take it there, or it is gone."),
		],
	}


# ---------------------------------------------------------------------------
# 6. Health, shields and dying
# ---------------------------------------------------------------------------

static func _ch_health() -> Dictionary:
	return {
		"id": &"health", "icon": "♥", "title": "Health and dying",
		"blurb": "The two numbers that end a run.",
		"blocks": [
			_p("The whole survival model is two numbers, and they are deliberately "
				+ "tiny so they fit on a stream overlay."),
			_kv("Health", "Set by your character. Reaching 0 with no Shields left "
				+ "ends the run, immediately, wherever you are."),
			_kv("Shields", "Each stops one hit outright, however big. The "
				+ "Temporary ones a game grants expire when you report it; the "
				+ "plain ones stay until something breaks them."),
			_p("The Shields that stay keep you alive at 0 Health — even at 0 Max "
				+ "Health — the way soul hearts do in Isaac. A price paid in Health "
				+ "(an event, a Blood Donation Machine, a deal) that runs past your "
				+ "Health takes one of those Shields per point instead. When the "
				+ "last one goes with no Health behind it, the run is over."),
			_h("Everything that can take Health off you"),
			_b("A follower striking you on a turn — every lost run hands the board "
				+ "one, and reporting a game near the Amulet hands it the extra "
				+ "turns on the pressure ladder."),
			_b("A few events and machines, which always say so before you press "
				+ "the button."),
			_b("Starving, for a player with Hunger: every game you finish, and "
				+ "every run you lose, while your Hunger is already at 0."),
			_p("Note what is NOT on that list. Taking a detour costs no Health. "
				+ "Failing a goal costs no Health directly — it costs you a "
				+ "follower, and the follower costs Health later. Nothing in this "
				+ "game hits you out of nowhere."),
			_h("Max Health"),
			_p("Items raise the cap, and raising the cap heals you by the same "
				+ "amount — a new heart arrives full. One relic deliberately "
				+ "arrives empty and says so on its own text. Lowering the cap "
				+ "takes the room and leaves the Health where it is, which only "
				+ "moves when it no longer fits."),
			_h("Levelling up"),
			_p("Your character carries a challenge that is offered every single "
				+ "game — beat a game without meta progression, unlock a new item, "
				+ "perfect a game. Meet it and you level, and you can level again "
				+ "the very next game. It is on the checklist with everything else "
				+ "and it is the most reliable income in the run."),
		],
	}


# ---------------------------------------------------------------------------
# Players (docs/players-design.md)
# ---------------------------------------------------------------------------

static func _ch_players() -> Dictionary:
	var blocks: Array = [
		_p("A run starts with two picks. First the PLAYER, which decides the "
			+ "run's extra rules and holds your Fractures. Then the CHARACTER, "
			+ "which sets your Health, your gold, what you start carrying and the "
			+ "challenge you level up by. Any player can play any character."),
	]
	for pl in Data.all_players():
		blocks.append(_h(pl.display_name))
		var a: AchievementData = Achievements.for_player(pl.id)
		if a != null:
			blocks.append(_note("Locked until you %s" % a.description.substr(0, 1).to_lower()
				+ a.description.substr(1)))
		if pl.mechanics.is_empty():
			blocks.append(_p("No extra rules: the game as it is."))
		for m in pl.mechanics:
			blocks.append(_kv(PlayerData.mechanic_name(m), PlayerData.mechanic_line(m)))
	blocks += [
		_h("Hunger"),
		_b("Your Hunger is the five food icons beside your character at the top "
			+ "left, one full icon per point. Every game you hand in — beaten, "
			+ "missed or escaped — costs 1."),
		_b("The game that empties it costs nothing more. After that, every game "
			+ "you finish and every run you lose costs %d Health until you eat."
			% HungerSystem.STARVE_DAMAGE),
		_b("Drinking any potion is +1. So is eating: press Eat beside the icons and "
			+ "click a piece of food in your pack or a food relic — it is gone, "
			+ "and you are +1. You cannot eat at %d." % HungerSystem.MAX),
		_h("Devil and Angel Deals"),
		_b("You FIND deal rooms the way Isaac does, instead of drawing them as "
			+ "events. After any game in which no enemy took your Health — never "
			+ "the first — a door may open before the game's own event. Damage "
			+ "you did to yourself (a potion you drank, a curse, a price you paid) "
			+ "does not count against it."),
		_b("The chance is %d%%, +%d%% if the floor's boss fell that game, and "
			% [roundi(DealRooms.BASE_CHANCE), roundi(DealRooms.BOSS_CLEAN_BONUS)]
			+ "+%d%% more if no enemy took your Health from the moment that boss "
			% roundi(DealRooms.FLOOR_CLEAN_BONUS)
			+ "walked on. A floor is the stretch from one difficulty-up boss to the "
			+ "next. Book of Revelations adds 17.5% while you hold it, The Book of "
			+ "Belial 12.5%."),
		_b("One door a floor. After one opens the chance is quartered for the "
			+ "rest of that floor and the next, and halved on the one after."),
		_b("The two marks beside your character show the odds: the Devil's and "
			+ "the Angel's share of a door opening after this game — or, between "
			+ "games, after the next one."),
		_h("Unidentified equipment"),
		_b("Every weapon you FIND is anywhere from -2 to +2 Stun, and you do not "
			+ "know which until you swing it (it reads \"Hero Sword +?\"). A "
			+ "Scroll of Identify tells you sooner. A weapon you start with is "
			+ "never rolled."),
		_b("CARDS that can be upgraded are rolled the same way: the number an "
			+ "upgrade would grow — Stun, Shield, charges, potions, loot — is -2 to "
			+ "+2, unknown until you play it — or, for a passive card like After "
			+ "Image, until it first fires (\"Cleave +?\", or \"Cleave +1?\" "
			+ "once it has been upgraded too). A Shield card that comes out below "
			+ "zero takes Shield away; Stun below zero does nothing."),
		_b("A minus is CURSED once you know it: it stays exactly where it sits in "
			+ "your pack — no moving, turning, dropping or smelting. Anything that "
			+ "lifts a curse lifts it, and a weapon freed that way always lays at "
			+ "least 1 Stun."),
	]
	return {
		"id": &"players", "icon": "👤", "title": "Players",
		"blurb": "The first pick of a run: its extra rules and its Fractures.",
		"blocks": blocks,
	}


# ---------------------------------------------------------------------------
# 7. The verbs
# ---------------------------------------------------------------------------

static func _ch_verbs() -> Dictionary:
	return {
		"id": &"verbs", "icon": "⚗", "title": "The verbs",
		"blurb": "Bash, Dash, Transmute, Scramble, Push.",
		"blocks": [
			_p("Verbs are how you change the board instead of playing it. They are "
				+ "small integer charges, they come from drops and items — no "
				+ "character starts with any — and they are gone once spent. Four of them reshape "
				+ "what you are being offered; one reshapes the battlefield."),
			_h("On the offering"),
			_kv("⛏ Bash", "DESTROY a game outright. It leaves the pool for the "
				+ "whole run and can never be offered again. Its slot refills from "
				+ "the same pool the offering came from — another game connected "
				+ "to where you stand, with its own fresh enemy — and if there is "
				+ "nothing left to connect, the slot simply goes. Bash is "
				+ "destruction, not a guaranteed reroll."),
			_kv("⚗ Transmute", "Swap a game for a random one, of any type, that "
				+ "is off the map entirely — a game no route could ever have "
				+ "reached. It is the only way those games are ever played. The "
				+ "swap sticks to the SPOT: the node keeps all its connections, so "
				+ "the road out is unchanged and only the game you play there is "
				+ "different."),
			_kv("⚡ Dash", "A total select. Skip the offering and move to ANY "
				+ "connected game, not just the ones on the table."),
			_kv("🎲 Scramble", "Reroll the whole offering — new games, new enemies. "
				+ "At a node with no spare neighbours the games hold and only the "
				+ "enemies change, which is still often what you wanted."),
			_h("On the board"),
			_kv("➠ Push", "Shove one follower one cell in any direction. See §5."),
			_h("What they are actually for"),
			_p("All of them are answers to a goal you cannot or will not do. Read "
				+ "the enemy on a card BEFORE deciding — that is the moment a "
				+ "Bash or a Transmute is worth spending, because after you travel "
				+ "the enemy is already on the board and only a bomb or the goal "
				+ "itself will move it."),
			_note("Two Bashes are refused outright: the Amulet game (destroying "
				+ "the win condition would make the run unwinnable), and the last "
				+ "card on the table with nothing to replace it. Scramble the "
				+ "offering instead and you are dealt a different fight."),
			_note("Traditional roguelikes have a setting of their own for "
				+ "Transmute. By default they swap for another Traditional game, "
				+ "which is arguably no relief at all — a Traditional game is the "
				+ "run's long haul. Turn on the other option in Settings and a "
				+ "Traditional game can transmute into any other type instead."),
		],
	}


# ---------------------------------------------------------------------------
# 8. Gold and shops
# ---------------------------------------------------------------------------

# An item's price at Fracture 0 — the manual quotes the ladder, not this run's
# surcharge (which the Fracture's own line says).
static func _item_price(rung: int) -> int:
	return ShopSystem.ladder_price(rung)

static func _ch_gold() -> Dictionary:
	return {
		"id": &"gold", "icon": "🛒", "title": "Gold and shops",
		"blurb": "The one reward you choose what to do with.",
		"blocks": [
			_p("Everything else the run pays you is a thing arriving — loot off "
				+ "a corpse, a chest off a level-up — and your only say is take it "
				+ "or leave it. Gold banks the decision instead."),
			_row(["Where gold comes from", "How much"], true),
			_row(["Enemy defeated", "+%d gold" % GameLoop2.GOLD_PER_ENEMY]),
			_row(["Boss defeated", "+%d gold" % GameLoop2.GOLD_PER_BOSS]),
			_row(["Item price", "Common %d, Uncommon %d, Rare %d, Legendary %d — "
				% [_item_price(0), _item_price(1), _item_price(2), _item_price(3)]
				+ "each step bigger than the last, so rarity costs more the rarer it gets"]),
			_row(["Loot price", "%d less than an item of its rarity, never under %d"
				% [ShopSystem.LOOT_DISCOUNT, ShopSystem.LOOT_MIN_PRICE]]),
			_row(["Carries between runs", "None of it. A run opens on your "
				+ "character and nothing else."]),
			_p("Every game stands two enemies and a boss walks on about every "
				+ "other game, so a run that clears most of its goals earns about "
				+ "four gold a game — somewhere around thirty to fifty in a whole "
				+ "run. Every purchase is still supposed to cost you something."),
			_p("Gold rides the DROP, not the corpse. Beating an enemy on time pays; "
				+ "clearing an old goal games later pays exactly the same, because "
				+ "the goal was the price either way. Bombing pays nothing at all."),
			_h("Where the shops are: the shop bar"),
			_p(("There are no shops on the map until you open one. The 🛒 SHOP "
				+ "BAR, on the board's DIFFICULTY strip, fills by one for every "
				+ "enemy you defeat (a boss is one too; a bomb is none). When it is "
				+ "full, a 🛒 Open Shop button comes up under the games to choose from: press "
				+ "it to open a shop at the game you are standing at. The first "
				+ "shop costs %d kills, and every shop after it one more.") % ShopSystem.BAR_BASE),
			_b("You shop BETWEEN games, never during one. While a game is in play "
				+ "the bar only counts; the 🛒 button is back the moment the game "
				+ "is over."),
			_b("The shop STAYS at that game for the rest of the run. Come back to "
				+ "the game and it is still there; the 🗺 map, the route and the "
				+ "game's card all wear a 🛒 so you can find it."),
			_b("One shop a game. A full bar keeps until you are standing at a "
				+ "game without one — but kills past a full bar are lost, so it is "
				+ "worth spending."),
			_h("The shelf"),
			_b(("%d items, rolled once, and they STAY. Buying marks a slot sold "
				+ "rather than clearing it.") % ShopSystem.STOCK_SLOTS),
			_b("So a shop you cleared out is a shop you know is empty, and a shop "
				+ "you left two items at is a reason to walk back."),
			_b("At a game with a shop, the bar reads Shop: press it to walk in. "
				+ "Once you have played the game a 🛒 Shop button also stands by "
				+ "the games to choose from."),
			_b("A Scramble charge rerolls the whole shelf, sold slots included."),
			_b("Buy loot with a full pack and it goes on the floor of the board. "
				+ "Pick it up (or trade for it) before your next game — a new game "
				+ "clears the floor."),
			_b("A shop card shows you what is left on a shelf you have already "
				+ "stood in — which is what makes going back a real decision. A "
				+ "shop you have never visited only tells you it is there."),
			_note("Transmute the game a shop stands at and it still sells — the "
				+ "shop belongs to the spot on the map, not to the game."),
		],
	}


# ---------------------------------------------------------------------------
# 9. Events and machines
# ---------------------------------------------------------------------------

static func _ch_events() -> Dictionary:
	return {
		"id": &"events", "icon": "✦", "title": "Events and machines",
		"blurb": "What happens between the games.",
		"blocks": [
			_p("An EVENT fires after every game you play — won, lost, or escaped. "
				+ "The games this is a map of are hour-long roguelikes, and the "
				+ "event is the beat in between: a decision that takes a minute "
				+ "and costs something."),
			_b("Every game pays one, and is then spent for the rest of the run — "
				+ "so walking a two-node loop is not a way to farm them."),
			_b("A game you were SENT to by another event pays none, and neither "
				+ "does the Amulet, where the run is already over."),
			_b("Which event you get is dealt from a shuffle bag: nothing comes "
				+ "round again until the rest of the deck has been seen."),
			_p("Events give items, gold, Health, charges, curses and statuses, and "
				+ "some of them send you somewhere or ask you to go and play a "
				+ "specific kind of game. Read the buttons — every one of them "
				+ "says what it costs and what it pays before you press it, "
				+ "including the real odds on anything that gambles."),
			_h("Machines"),
			_p("A machine is a thing in the room rather than a room. An event ends "
				+ "when you answer it; a machine stands in front of you for as "
				+ "long as you are on that game, and travelling on is what ends "
				+ "it. Several can be there at once."),
			_p("Machines draw under the board, and their buttons "
				+ "are greyed rather than hidden when you cannot use them — the "
				+ "button itself tells you why. Jammed. Full. Needs 1 Bomb. A "
				+ "machine is a physical object and its buttons do not disappear "
				+ "because you are broke."),
			_note("The Donation Machine's bank is the one number in this game that "
				+ "is not about the current run. It survives your death."),
			_h("Devil and Angel Rooms"),
			_p("The Binding of Isaac's deal rooms, as a rare event. Its door shows "
				+ "first; walk in and the statue is there with %d to %d items, "
				% [2, 4] + "four only rarely."),
			_kv("Devil Room", "Each item costs Max Health by its rarity: %s for "
				% ", ".join(PackedStringArray(DealRooms.PRICE_BY_RARITY.map(func(n): return str(n))))
				+ "Common to Legendary. A price bigger than your Max Health takes "
				+ "all of it, and you live on only if you hold a Shield. With no "
				+ "Max Health left, a deal costs %d Shields." % DealRooms.SHIELD_PRICE),
			_kv("Angel Room", "Every item is free, but take one and the rest vanish."),
			_b("The first deal door of a run is always the Devil's. After that each "
				+ "door has a %d%% chance of being the Angel's, and putting %d Gold "
				% [roundi(DealRooms.ANGEL_BASE_FLIP), DealRooms.DONATION_NEEDED]
				+ "into a Donation Machine since the last difficulty up adds another "
				+ "%d%% coin flip." % roundi(DealRooms.DONATION_FLIP)),
			_b("Take one Deal with the Devil and no Angel Room will ever open for "
				+ "you again that run. Walk away from your first Devil Room without "
				+ "going in, and the next door is guaranteed to be an Angel's."),
			_b("Relics that raise the Devil Deal chance — Book of Revelations, The "
				+ "Book of Belial — work for every player. Hold one and the chance "
				+ "shows beside your character; it is rolled once each difficulty "
				+ "up, after the game the difficulty up lands in, for a bonus door "
				+ "before that game's event — whether or not an enemy hurt you."),
		],
	}


# ---------------------------------------------------------------------------
# 10. What you carry
# ---------------------------------------------------------------------------

static func _ch_pack() -> Dictionary:
	return {
		"id": &"pack", "icon": "🎒", "title": "What you carry",
		"blurb": "Items, scrolls, statuses, curses and Luck.",
		"blocks": [
			_p("The strip above the board is your pack — relics and scrolls "
				+ "together, one row of tokens, because both are things you are "
				+ "carrying."),
			_h("Items"),
			_p("Every defeated enemy drops one, so the item table IS the reward "
				+ "economy. Most are passive and simply apply; some are Usable and "
				+ "carry their own button on the token; a few only fire on a "
				+ "trigger, like after beating a game or when a game is selected."),
			_p("Rarity runs Common, Uncommon, Rare, Legendary — and there are "
				+ "relics off that ladder entirely, from bosses and events, out of "
				+ "pools nothing else can reach."),
			_h("Scrolls"),
			_p("Scrolls arrive UNIDENTIFIED. You do not know what one does until "
				+ "you read it or identify it, and they are not all good — each "
				+ "has a leaning, positive, negative or neutral, and reading a "
				+ "mystery one is a real gamble."),
			_b("Reading one identifies that type forever. So does a Scroll of "
				+ "Identify — and one drop in ten is a Scroll of Identify, so the "
				+ "way out of not knowing is the most common thing you find. "
				+ "Amnesia can make you forget one again."),
			_b("The good ones Stun an enemy — it loses that many turns — or "
				+ "teleport you across the "
				+ "map. The bad ones spawn an enemy, or hand every enemy on the "
				+ "board a permanent +1 Strength. Scroll of Fire is the one that "
				+ "cuts both ways: it sets the front column alight and you with "
				+ "it."),
			_h("Pills"),
			_p("Pills are the same gamble learned by COLOUR: each run deals the "
				+ "ten pills a capsule each, and taking one teaches you what that "
				+ "colour means for the rest of the run. One in twenty arrives as "
				+ "an oversized HORSE pill, which does a stronger version of the "
				+ "same thing."),
			_b("A GOLDEN pill is rarer still. Every time you take it, it does a "
				+ "random pill's effect, good or bad — a golden horse pill does the "
				+ "horse dose — and it stays in your pack, with a 1-in-10 chance "
				+ "to be used up each time. It teaches you no colour."),
			_h("Statuses"),
			_p("A status is first of all a clause bolted onto a GOAL, which is the "
				+ "only currency this game has. That is how an item or an event can "
				+ "make the run harder or easier without knowing anything about "
				+ "goals. It also does something on the BOARD."),
			_kv("A goal", "A standing objective of your own, offered every game and "
				+ "paid every time you meet it."),
			_kv("A clause", "ANDed onto goals and REQUIRED. On you, it tightens "
				+ "every enemy's goal. On an enemy, just that one's."),
			_kv("A bonus", "An optional extra objective, claimable for a reward and "
				+ "free to ignore."),
			_kv("A demand", "An obligation with a price. It pays nothing for being "
				+ "met, and charges you at the end of any game you did not meet it."),
			_kv("A tick", "A row on an enemy you can tick ANY TIME, the enemy still "
				+ "standing. Ticking it switches the status on for that enemy; "
				+ "unticking switches it off."),
			_kv("A way out", "An alternative to an enemy's goal — do this instead "
				+ "and that enemy is cleared. It counts as a clear and not as a "
				+ "win: nothing about it goes on the record, because you never did "
				+ "what it asked. Never offered on a boss."),
			_p("The six of them, and what they do in a fight:"),
			_kv("Strength", "Every hit that enemy lands is worth 1 more per stack. "
				+ "On YOU, every Stun you deal lands 1 more per stack — a card, a "
				+ "weapon, a scroll, a bomb, an item, each body it reaches. Not "
				+ "the Stun an enemy takes for surviving its goal's hit."),
			_kv("Speed", "It closes one extra tile per stack, every turn — so it "
				+ "reaches you sooner than the board looks like it should."),
			_kv("Dexterity", "It gets a Shield per stack. Each one stops a whole hit "
				+ "and is spent doing it, so a shielded enemy takes an extra goal "
				+ "per shield to put down. On YOU, every time loot gives you "
				+ "Shields you get 1 more per stack — not the Shields for choosing "
				+ "a game."),
			_kv("Marked", "Everything that lands on it is DOUBLED and goes straight "
				+ "through Shields. On YOU it is a debt as well: every game, get 2 "
				+ "achievements in one run of the game you are playing — or a random enemy on "
				+ "the board gains 3 Strength. It lasts a game per stack. On an "
				+ "ENEMY the same condition pays a chest instead, so a marked body "
				+ "is worth engaging."),
			_kv("Burn", "It hits for half. On YOU it is a debt instead: every game, "
				+ "beat the run while skipping or trashing 3 items — or take 3 "
				+ "damage once the enemies have swung. It lasts a game per stack. "
				+ "On an ENEMY its goal grows a way "
				+ "out: beat the run while skipping or trashing 3 items. And it burns "
				+ "PAPER: every time Burn lands on you there is a 1-in-4 chance "
				+ "that one random scroll in your pack goes up with it. Pills "
				+ "and potions are safe."),
			_kv("Poison", "On YOU it is a debt: every game, defeat an enemy using a "
				+ "status effect — or take as much damage as you have stacks. It "
				+ "lasts a game per stack. On an ENEMY it is a tick: once you "
				+ "defeat an enemy using a status effect, tick it and that enemy "
				+ "deals 1 less damage per stack, down to 0. It loses a stack every "
				+ "turn it takes."),
			_kv("Freeze", "On YOU it is a debt: every game, don't freeze or lock "
				+ "anything — or take 3 damage. It lasts a game per stack. On an "
				+ "ENEMY it is a box you can tick every game it is on the board: "
				+ "tick it if you didn't freeze or lock anything, and when you "
				+ "complete the game it gains 1 Stun. Beat its goal while the box "
				+ "is ticked and it FREEZES where it stood instead of leaving the "
				+ "board — its kill still pays. A frozen body has 1 Health and "
				+ "blocks its lane like a poop: only enemies can damage it, and "
				+ "you can push it once, for free, sliding it up to 3 squares in "
				+ "any direction. "
				+ "Fire melts it off the board. On the board, a frozen enemy has a "
				+ "10% chance per stack to lose each turn — no swing, no step — and "
				+ "Luck tips that roll your way. "
				+ "Burn and Freeze cancel each other "
				+ "out: an enemy carrying one that gets the other loses both."),
			_b("A piece's text shows its Stun and Shield numbers as they will land — "
				+ "GREEN when Strength, Dexterity or an upgrade raised them, RED when a "
				+ "downgrade lowered them. On a \"for each\" piece the bonus is on "
				+ "each one: Strength 2 makes \"Stun 1 for each\" Stun 3 for each."),
			_b("Each status says what it does to you and to an enemy separately. "
				+ "Speed is felt by enemies only — you have no tile to close. "
				+ "Marked on YOU doubles every hit you take and goes straight past "
				+ "the shields you were counting on to stop it. Burn's halving is "
				+ "enemies only: there is no attack of yours for a halving to sit "
				+ "on."),
			_h("The ground: tiles and units"),
			_p("Two things can be on a square of the board that are not a body, and "
				+ "they layer — a unit stands on top of a tile effect. Mostly they "
				+ "do not BLOCK anything: an enemy walks in and whatever is there "
				+ "reacts. Wherever an item or a scroll names one, hover the chip "
				+ "under its description to read it. An enemy that FLIES passes over "
				+ "the ground: Ice, Web, Glass and Landmines do nothing to it. Fire "
				+ "still burns it, and a poop or a frozen body still blocks it. "
				+ "A tile is drawn across the bottom of its square so the body on it "
				+ "stays readable; to see the ground clearly, hover the Tiles chip "
				+ "above the board or hold Ctrl, and every tile fills its square "
				+ "with its name while the bodies fade."),
			_kv("Fire (a tile effect)", "Anything that walks into it, or starts its "
				+ "turn standing in it, takes +1 Burn — and so does anything the "
				+ "fire is lit UNDER, on the spot. A big body pays for every "
				+ "burning square it covers. It burns for 3 GAMES — not turns — "
				+ "wherever it is lit. Scroll of Fire lights the whole front "
				+ "column, Red Candle lights one square you pick in columns 2-3, "
				+ "and Hot Bombs leaves it on every square a bomb went off over."),
			_kv("Ice (a tile effect)", "Anything that walks onto it, or is pushed "
				+ "onto it, gains +1 Freeze and SLIDES on the way it came until "
				+ "something stops it or it is off the ice — and every square of "
				+ "ice it slides onto adds another Freeze. A frozen body pushed onto "
				+ "ice slides on past its 3 squares. It stays until something "
				+ "removes it. A BURNING "
				+ "enemy loses 1 Burn instead of freezing, and the square melts; "
				+ "fire laid on ice melts it and leaves nothing there."),
			_kv("Landmine (a unit)", "Steps on it, and it explodes: no Bomb of "
				+ "yours is spent, but it counts as one, so every bomb relic in "
				+ "your pack reads it — Brimstone widens the blast, Blood Bombs "
				+ "heals you, and Hot Bombs and Sticky Bombs leave a tile in the "
				+ "crater (Fire, and Web that stuns whatever walks in). Like a bomb "
				+ "it destroys rather than defeats, so nothing "
				+ "drops. Landmines lays one after every game you finish."),
			_kv("The two together", "Fire and a mine cannot share a square. "
				+ "Whichever arrives second, the heat sets the mine off and the "
				+ "blast blows the fire out."),
			_kv("Poops (units that block)", "A WALL. Nothing can step onto one, so "
				+ "an enemy that reaches it spends its step hitting it instead, for "
				+ "exactly what it would hit you for. A Ranged enemy's shot hits "
				+ "the first poop in its lane instead of you. "
				+ "You can break it too — a bomb, a thrown potion, anything that hits "
				+ "the ground. Broken, it pays out whoever broke it: a Poop drops a "
				+ "piece of loot or lets a fly out, a Golden Poop pays gold, a "
				+ "Rainbow Poop heals you for 3."),
			_b("Enemies steer around mines when they have anywhere else to go, and "
				+ "walk straight through them when they don't — a body in the lane "
				+ "is a wall that might never move, a mine is a toll paid once. So "
				+ "a minefield SHAPES where they come at you rather than stopping "
				+ "them."),
			_h("Curse cards"),
			_p("A curse is a card that goes in your loot pack. Events, a few "
				+ "enemies, the Calling Bell and the Amnesia pill hand them out; "
				+ "they never drop as ordinary loot. When you get one, the loot "
				+ "screen opens and you have to put it in a slot. You can't skip "
				+ "it, so if your pack is full, use or bin something to make room."),
			_p("You can never bin a curse, leave it on the table or put it down "
				+ "on the board. Some only take up the slot; some do more. Debt "
				+ "costs you 2 Gold after every game. Guilty leaves on its own "
				+ "once you have defeated 5 enemies, and its square counts them. "
				+ "Normality lets you use only 3 pieces of loot or active items "
				+ "each game (Bash, Dash and the other verbs don't count). Pain "
				+ "costs 1 Health every time you use loot or an active item. "
				+ "Decay deals 1 damage at the end of every game, which a Shield "
				+ "can block. Regret costs 1 Health at the end of every game for "
				+ "every 2 pieces of loot in your pack and on the board. A Scroll of "
				+ "Remove Curse or anything that destroys loot gets rid of one, "
				+ "unless its keywords say otherwise:"),
			_kv("Unmovable", "It can't be moved. It stays in the slot you put it "
				+ "in, and the bag it sits in can't move either. Poor Sleep is "
				+ "Unmovable."),
			_kv("Eternal", "It can't be destroyed, not even by a Scroll of Remove "
				+ "Curse. Curse of the Bell is Eternal."),
			_kv("Ethereal", "It goes away on its own after 3 games, win or lose, "
				+ "and its square counts them. Clumsy is Ethereal."),
			_p("A cursed weapon or card (a minus one you found "
				+ "unidentified) counts as a curse too."),
			_h("Luck"),
			_p("Every 2 points of Luck are one more roll for sure, and a point left "
				+ "over is a 50% chance at one more; the better result is kept. It "
				+ "compounds rather than adding — a 25% chance is really 34% at 1 Luck, "
				+ "44% at 2 and 51% at 3. It reaches every "
				+ "random decision the run makes: item rarity, chest sizes, shop "
				+ "stock, scrolls, machines — and the chance a lost run stands an "
				+ "enemy up, which Luck pushes DOWN."),
			_p("Negative Luck is the same machine backwards — the same extra "
				+ "rolls, keep the worse. And any odds the game shows you are the odds your "
				+ "Luck will actually roll, not the number on the sheet."),
		],
	}


# ---------------------------------------------------------------------------
# 11. Bosses and difficulty
# ---------------------------------------------------------------------------

static func _ch_bosses() -> Dictionary:
	return {
		"id": &"bosses", "icon": "⚠", "title": "Bosses and difficulty",
		"blurb": "The clock you ride, and what rides in on it.",
		"blocks": [
			_p("There are two difficulty axes. The pressure ladder in §2 is the "
				+ "one you steer. This is the one that ticks up on its own."),
			_p(("The tier counts SPAWNS, not games: every time bodies land — "
				+ "arriving at a game, or losing with nothing down — is one spawn, "
				+ "and every %d of them the run's tier goes up: Low, Medium, High, "
				+ "Insane, and there it stops. A higher tier means enemies that hit "
				+ "harder — and a bigger board to cross before they reach you, "
				+ "which is the counterweight.") % RunDifficulty.games_per_tier()),
			_h("Where bosses come from"),
			_b("The AMULET stands a boss of the current tier, alone."),
			_b(("Every %d%s spawn lands a boss ON TOP of whatever else was "
				+ "arriving — so a lost run can be the one that brings a boss.") % [
				RunDifficulty.games_per_tier(),
				"rd" if RunDifficulty.games_per_tier() == 3 else "th"]),
			_p("The count to the next one is on the strip over the board, and the "
				+ "spawn before it is announced in a popup, once."),
			_p("A boss is a different set of rules:"),
			_b("A boss's goal is a tighter version of an ordinary one — the true "
				+ "ending, not the ending; deathless, not merely won."),
			_b("It hits for 3 to 9, where an ordinary enemy hits for 1 to 4."),
			_b("It drops a Boss relic, out of a pool nothing else can reach."),
			_b("Bombs do it no damage at all. The goal is the only thing that "
				+ "removes it. You can still throw one — it spends the charge and "
				+ "deals nothing, but what the blast LEAVES still lands, which is "
				+ "how Hot Bombs burns a boss and Sticky Bombs webs one."),
			_note("A boss cannot be dashed past either. It follows you like "
				+ "everything else on the board, and only its goal removes it."),
			_h("Locations"),
			_p("The run is always SOMEWHERE. It starts in a Low location, and every "
				+ "difficulty up moves it to a new one of the new tier — Burning "
				+ "Basement, The Hive, the Dark Room. You do not choose it. The "
				+ "one you start in is shown on the entrance screen; a new one "
				+ "arrives with a toast of its picture and the new difficulty, and "
				+ "sits beside the difficulty on the strip over the board, glowing "
				+ "NEW until you click it. Hover it to read it; click it to open it."),
			_b("Some do something WHEN YOU ENTER — once, with the first game you "
				+ "pick there: bodies of their kind walk on, fire is lit, poops are "
				+ "left on the board. A location dealt in the middle of a game waits "
				+ "for the next one, so nothing lands in a game you are already "
				+ "playing."),
			_b("Some change a rule for as long as you are there: damage you take "
				+ "is doubled, or one game on every offering is a free rift."),
			_b("Some have a TRADE you can make a few times while you are there — "
				+ "the button is in the location's window, greyed with the reason "
				+ "when you cannot pay."),
			_b("Most LEAN the rolls: things carrying their tag — enemies, bosses, "
				+ "relics, loot — turn up a little more often there. Burning "
				+ "Basement's fire things are 20% likelier."),
			_note("A location has no goal and nothing to fail. It lasts until the "
				+ "next difficulty up, and then the run moves on."),
		],
	}


# ---------------------------------------------------------------------------
# Fractures (docs/fracture-design.md)
# ---------------------------------------------------------------------------

# The ladder is read off Fracture itself, a line per level, so this page and the
# picker's hover say the same thing and a reordered ladder moves both.
static func _ch_fractures() -> Dictionary:
	var ladder: Array = [_row(["Fracture", "What it adds"], true)]
	for lv in range(1, Fracture.MAX + 1):
		ladder.append(_row(["%s%d" % [Fracture.GLYPH, lv], Fracture.change_text(lv)]))
	return {
		"id": &"fractures", "icon": Fracture.GLYPH, "title": "Fractures",
		"blurb": "Ten harder runs, unlocked one at a time.",
		"blocks": [
			_p("A Fracture is a harder run. There are ten, and each one keeps every "
				+ "Fracture below it: Fracture 6 is Fractures 1 to 6 together. "
				+ "Fracture 0 is the game as it is."),
			_h("Unlocking them"),
			_b("They unlock PER PLAYER, whichever character you play. Win a run as "
				+ "a player to open Fracture 1 for them; win at their highest "
				+ "Fracture to open the next."),
			_b("Pick the level on the player select, in the row under the player. "
				+ "It stays on whatever you picked last for that player."),
			_b("A custom run can be played at any Fracture that player has "
				+ "unlocked, but it is practice: it unlocks nothing and wins no "
				+ "trophy."),
			_h("The ladder"),
		] + ladder + [
			_h("What you get for it"),
			_b("Every repeat win pays 10% more XP per Fracture: 55 at Fracture 1, "
				+ "100 at Fracture 10, where an ordinary repeat win pays 50."),
			_b("A game's 🏆 and a character's 🏆 carry the highest Fracture they "
				+ "were won at."),
			_h("Fracture 10: the Collapse"),
			_p("Beating the Amulet does not end the run. You pick it up, every game "
				+ "you played is fractured into one you have not, and the run is won "
				+ "by carrying the Amulet back to the game you started on. Arriving is "
				+ "enough: you do not play it again. The road home is as long as the "
				+ "road out, and everything still on the board comes with you."),
			_note("The level you are playing is beside your portrait at the top of "
				+ "the screen. Hover it for everything that level is doing."),
		],
	}


# ---------------------------------------------------------------------------
# 12. When it goes wrong
# ---------------------------------------------------------------------------

static func _ch_wrong() -> Dictionary:
	return {
		"id": &"wrong", "icon": "🛟", "title": "When it goes wrong",
		"blurb": "Recovery, in the order things actually go wrong.",
		"blocks": [
			_p("Every one of these is a normal Tuesday, not a mistake. This is the "
				+ "chapter to open when a run is going badly."),
			_h("I cannot do this goal"),
			_p("Decide BEFORE you travel, while the card is still open. Bash the "
				+ "game if you never want to see it again; Transmute it if you "
				+ "want a different game in the same spot with the road unchanged; "
				+ "Scramble the whole offering if none of the three appeal. Once "
				+ "you travel, the enemy is on the board and only a bomb or the "
				+ "goal itself will move it."),
			_h("I already travelled and I still cannot do it"),
			_p("Beat the game anyway. You move on, the enemy follows, and its goal "
				+ "goes on your checklist where you can clear it in some LATER "
				+ "game that happens to suit it. That is not a loss, it is a debt "
				+ "— and debts in this game are payable in any currency."),
			_h("I keep losing runs of this game"),
			_p(("Each lost run hands the board a turn, and the board is closer "
				+ "every time. After %d lost runs (%d at a Traditional game) Escape "
				+ "opens: it pays no chest and costs at least two enemies unless you "
				+ "beat a goal here, but it stops the bleeding, and every goal stays "
				+ "on your checklist to clear somewhere friendlier.") % [
				GameLoop2.ESCAPE_AFTER_LOST_RUNS,
				GameLoop2.ESCAPE_AFTER_LOST_RUNS_TRADITIONAL]),
			_p("And beat ONE body's goal if you possibly can — any goal on the list. "
				+ "A game that ends with no goal beaten stands one more enemy up."),
			_h("I have four followers and they are killing me"),
			_p("In rough order of what to try:"),
			_b("ROUTE AWAY from the Amulet. Getting back to five or more hops "
				+ "means a game you finish with a body down stands nobody new up. "
				+ "That is the biggest single lever in the game and it costs only "
				+ "games."),
			_b("Pick cards whose games can pay off SEVERAL old goals at once. Read "
				+ "the checklist first and choose the game to fit it, rather than "
				+ "the other way round."),
			_b("Clear an old goal even if you cannot beat this game — it kills "
				+ "that follower on the spot, wherever it is standing."),
			_b("Bomb the ordinary enemies. No drop and no gold, but a dead enemy "
				+ "is a dead enemy."),
			_b("Push the front-line body backwards to buy a turn, or sideways to "
				+ "unjam a lane."),
			_b("Clear a game first try. Nothing you never lost is a turn the "
				+ "stack never took, and the whole shield pool is still standing "
				+ "when you report — a stack that cannot reach your Health is a "
				+ "stack you can outlast."),
			_h("The offering is all dead ends"),
			_p("Dash is a total select — it ignores the offering and lets you move "
				+ "to any connected game at all. It is the right answer to a bad "
				+ "table far more often than people spend it."),
			_h("I want to stop"),
			_p("Save and quit from the menu. Nothing decays, nothing expires, and "
				+ "the run will be exactly where you left it. You are meant to be "
				+ "away playing something else — that is the game."),
		],
	}


# ---------------------------------------------------------------------------
# 13. Where every number is
# ---------------------------------------------------------------------------

static func _ch_screen() -> Dictionary:
	return {
		"id": &"screen", "icon": "◎", "title": "Where every number is",
		"blurb": "A map of the screen. Nothing is drawn twice.",
		"blocks": [
			_p("There is no HUD strip. Every number is drawn once, by whatever "
				+ "owns it, which takes a moment to learn and then never gets in "
				+ "the way."),
			_kv("Health, shields, statuses", "On the hero, on the left of the "
				+ "board. Hearts under the portrait, one shield over it per shield "
				+ "you have — the ones that stay nearest your face, the Temporary "
				+ "ones after them with a clock on them. Anything wearing that "
				+ "clock is going away, statuses included."),
			_kv("Gold", "A chip in the top bar."),
			_kv("Your road and the Amulet", "Across the top bar: every game you "
				+ "have played, oldest first, with arrows between them, and at the "
				+ "far right, ringed gold, the Amulet and how many steps away it "
				+ "is. Hover any of them for the game's profile."),
			_kv("Difficulty and location", "The first line of the DIFFICULTY strip "
				+ "over the board: the tier (Low to Insane) with its four pips, and "
				+ "the location you are in on the right — hover it, or click it."),
			_kv("Amulet pressure", "The second line of the DIFFICULTY strip: how "
				+ "many spawns until the next difficulty up, how far the Amulet is "
				+ "and the pressure that puts on you (its two pips, in the band's "
				+ "colour — empty out in the wilds), and on the right what ending "
				+ "THIS game will stand up (☠ +N when this game ends). The strip "
				+ "takes the band's colour."),
			_kv("Where your shops are", "A 🛒 on the game's card, on the 🗺 map and "
				+ "on the route ladder. The bar beside your gold says how close the "
				+ "next one is."),
			_kv("Push and Bomb charges", "Under your portrait on the board: an "
				+ "icon and the number left, each one a button. One you have none "
				+ "of is not shown. Hover it for its name."),
			_kv("Everything you carry", "The panel over the board is your items "
				+ "on the left and a small picture of your loot pack on the right. "
				+ "Click the small pack (or press Tab) to open it. Full beside it "
				+ "opens the full inventory: every item, the pack, your stats, "
				+ "your resources, your statuses, the curse cards you carry and "
				+ "the loot lying on the floor — drag a piece between the pack and "
				+ "the floor to pick it up or put it down. Using a piece there "
				+ "keeps you there, unless it has to be aimed at the board."),
			_kv("The fallen", "Every enemy this run has put down is the Fallen "
				+ "tab of the History, in the bar at the top."),
			_kv("Statuses on an enemy", "Stun is drawn on a body as itself, with "
				+ "its stacks. Any other status is an arrow: a ▲ means it carries a "
				+ "buff, a ▼ a debuff. Hover the body to see which, and a bigger "
				+ "picture of it."),
			_kv("Bash, Dash, Transmute, Scramble", "Chips on the row under the "
				+ "offering, once you have a charge — a verb at 0 is not shown. Dash "
				+ "and Scramble act at once; Bash and Transmute ARM, and the next card "
				+ "you click is the one they hit."),
			_kv("Luck and Rift Keys", "On the same row. Luck shows whenever it is "
				+ "not 0 (bad Luck too); Keys always show."),
			_kv("Shields a game would grant", "On the offering's hover line, and in "
				+ "full on the card."),
			_kv("What is waiting at a game", "Hover its cover: the enemy's picture "
				+ "and its goal, on one line under the offering."),
			_kv("Anything else on the page", "Hover it. An enemy, a status, a relic "
				+ "and the enemy-turns readout each show a small card — the short "
				+ "version of what clicking them opens."),
			_kv("Where you have been", "The strip across the top: every game you "
				+ "have played, in order, with a dashed arrow to the Amulet."),
			_kv("What you owe", "The checklist, left column."),
			_kv("What is chasing you", "The board, right column."),
			_h("Elsewhere in the menus"),
			_kv("→ Optimal Path", "The shortest road from where you stand to the "
				+ "Amulet, rung by rung, with your shops marked. While the offering "
				+ "is up it IS the offering, opened as a window over the page."),
			_kv("🗺 Map", "The Optimal Path from where you stand. It lives in the "
				+ "header, so it opens from anywhere in a run, mid-game included. "
				+ "The switch at its top flips to the Full map: the whole drawn "
				+ "map with your route and the run's rifts on it, and back. On the "
				+ "full map, Owned (the default) draws only the games you own "
				+ "and the lines between them; All games draws every one. Each "
				+ "game's box is outlined in its type's colour, and clicking one "
				+ "lights its lines in that colour, cased in orange where a line "
				+ "is a step of the optimal path. Click a line for who inspired "
				+ "whom and its proof. Hover or click a rift's swirl for the game "
				+ "inside it."),
			_kv("🗺 Map (Extras)", "The same full map outside a run, from the "
				+ "main menu's Extras: every game and who inspired whom, with "
				+ "All games / Owned to narrow it. Not a run tool — a thing to "
				+ "look at."),
			_kv("Collection", "Every item, scroll, enemy, event and status in the "
				+ "game, and whether you have met it."),
			_kv("🏆 Tier List", "Your own ranking of every game you have beaten, "
				+ "across all runs, with the notes you wrote at the time."),
			_kv("⚙ Custom Run", "Build a run out of a chosen slice of the catalog "
				+ "— which games can be on the map, which can start it, which can "
				+ "be the Amulet, and how long the road is."),
		],
	}
