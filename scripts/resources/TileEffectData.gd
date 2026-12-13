class_name TileEffectData
extends ContentData

# Static definition of a TILE EFFECT — something that sits on ONE CELL of the
# battlefield and acts on whatever stands in it (docs/games-first-redesign.md
# §17). Source-of-truth content lives in the `tiles2.0` sheet of
# tools/Roguelikes.xlsx and is generated into data/tiles2.0/*.tres by
# tools/generate_tile_tres.py.
#
# A tile effect is the third thing that can be on the board, after a body and the
# empty ground under it. It is NOT a status: a status rides a body and goes where
# the body goes, while a tile effect stays where it was put and bites whoever
# walks into it. That is the whole distinction, and it is what makes Fire a way to
# threaten ground the player cannot reach rather than a body they have to aim at.
#
# It layers UNDER a unit (UnitData): a unit stands on a tile effect, and the two
# are separate sheets and separate resources precisely so that they can. What
# happens when a particular pair meets is authored in `interactions` — Fire and a
# Landmine annihilate each other — rather than hard-coded anywhere.

# id, display_name and file are ContentData's.

# The sheet's Description column: the author's one-line wording, shown verbatim in
# the keyword dropdown wherever an item or a scroll names this tile. The engine
# never parses it — what it runs on is `triggers` — but a drift between the two is
# a content bug worth being able to see.
@export var description: String = ""

# HOW LONG IT BURNS, in GAMES (the sheet's Decay column, "3 Games"), and 0 for a
# tile effect that never goes out on its own. Games rather than turns: how many
# turns a game buys is read off the distance to the Amulet (§7.4), so a tile
# authored in turns would be worth three times as much out in the wilds as it is
# on the Amulet's doorstep — the same content, strongest where it is needed least.
# Ticked once per game RESOLVED, beaten or not (GameLoop2.beat_game).
@export var decay_games: int = 0
# A CLOCK MEASURED IN BITES RATHER THAN IN GAMES (the sheet's `Until Triggered`).
# The tile goes out the moment it fires on something, whenever that is. Web is the
# roster's first and it is what makes a web a web rather than a slower fire: you
# walk into it once, and a web nobody steps in is still there three games later
# where a fire nobody steps in is not. Mutually exclusive with `decay_games` in
# practice — a tile with both would be counting two clocks — but not enforced,
# because a future tile that burns out EITHER way is a coherent thing to author.
@export var decay_on_trigger: bool = false
# The Decay column verbatim, for the dropdown — the prose the player reads, beside
# the number the engine counts down.
@export var decay_text: String = ""

# WHAT IT DOES, as trigger name -> Array of effect dicts:
#
#   enemy_enters      a body's footprint newly covered this cell — it stepped in,
#                     spawned onto it, was pushed into it, or the board grew and
#                     reseated it there.
#   enemy_turn_start  a body was ALREADY standing here when an enemy turn began.
#                     The pair is what stops parking on a fire tile being free:
#                     walking in costs a stack, and so does staying.
#   enemy_attacks     a body standing here SWUNG — at you, at a poop, or shoved
#                     into you by a full board (Glass: walking in cuts you, and
#                     so does fighting from it — but not merely standing there,
#                     which Bleed would not care about).
#
# Each effect is a Dictionary with an "op" plus op-specific keys:
#   {"op": "apply_status", "status": "burn", "value": 1}
#   {"op": "detonate"}                     (units; see UnitData)
@export var triggers: Dictionary = {}

# WHAT HAPPENS WHEN IT MEETS SOMETHING ELSE, as "<kind>:<id>" -> Array of outcome
# tokens, where <kind> is "unit" or "tile":
#
#   {"unit:landmine": ["detonate_unit", "remove_tile"]}
#
#   detonate_unit  the unit on the cell goes off where it stands
#   remove_tile    this tile effect is cleared
#
# BOTH SIDES of a pairing author the same outcome (Fire names the Landmine and the
# Landmine names Fire), because Fire meeting a mine and a mine meeting Fire are
# one event and the player will look it up from whichever of the two they are
# holding. The runtime unions the two lists, so an interaction authored on one
# side only still resolves.
@export var interactions: Dictionary = {}

# The art base name (`file`, ContentData) is under res://images2.0/tiles/ (the
# sheet's Img column).
#
# HOW THE BOARD DRAWS IT (the sheet's `Draw`): "strip", a band across the bottom
# of the square laid OVER the body standing there (Fire, Web), or "floor", the
# whole square UNDER the body, as Crypt of the NecroDancer draws its floors (Ice,
# the owner, 30 Nov 2026). A floor tile is pixel art drawn at a whole multiple.
@export var draw: String = "strip"

# WHICH LAYER it lies in (the sheet's `Layer` column): "ground" (blank — Fire,
# Web, Ice, which replace or cancel each other) or "top" (Glass, the owner, 6 Dec
# 2026: "it should work on top of both ice and fire"), which lies OVER whatever
# the ground is and leaves it there, both biting. GameLoop2.tiles_top.
@export var layer: String = "ground"

# WHAT IT IS (the sheet's `Tags` column, lowercased). `ground` is the one the
# board reads today: a tile lying on the floor, which a body with FLYING passes
# over untouched (Ice, Web, Glass; Fire is not ground — it still burns a flyer.
# The owner, 12 Dec 2026). Not the same thing as `layer` above, whose "ground"
# is only which of the two tile layers it sits in.
@export var tags: PackedStringArray = PackedStringArray()

func has_tag(tag: StringName) -> bool:
	return tags.has(String(tag))

# Does Flying pass over it?
func is_ground() -> bool:
	return has_tag(&"ground")

func is_floor() -> bool:
	return draw == "floor"

func is_top() -> bool:
	return layer == "top"

# Does a body that enters this tile SLIDE on the way it came (Ice's `slide`)?
func slides() -> bool:
	for eff in effects_for(&"enemy_enters"):
		if String((eff as Dictionary).get("op", "")) == "slide":
			return true
	return false

# Loaded eagerly — there is a handful of tile effects, unlike the 854 game covers
# that forced GameData's lazy path.
@export var image: Texture2D

# The effects one trigger fires, or [] when this tile does nothing on it.
func effects_for(trigger: StringName) -> Array:
	var got = triggers.get(String(trigger), [])
	return got if got is Array else []

# Does this tile act on `trigger` at all? Cheaper than building the array for the
# common case of a cell that has nothing to say about a turn beginning.
func has_trigger(trigger: StringName) -> bool:
	return not effects_for(trigger).is_empty()

# The outcome tokens for meeting `kind`/`id`, or [] when the pair is inert.
func interaction_with(kind: StringName, other_id: StringName) -> Array:
	var got = interactions.get("%s:%s" % [kind, other_id], [])
	return got if got is Array else []

# How long a freshly-applied tile lasts, in games. Separate from `decay_games` so
# a caller reads intent rather than a field that also means "never".
func starting_life() -> int:
	return maxi(0, decay_games)

# THE ONE PLACE A TILE EFFECT'S WORDS ARE BUILT — the board's hover, the keyword
# dropdown an item or a scroll that names it carries, and anything else that
# describes one all come here, so they cannot disagree about what Fire does. Pass
# `games_left` for a tile actually standing on the board and it says how much of
# it is left; leave it at -1 for the catalog reading, which describes the tile
# rather than any particular instance of it.
func tooltip_for(games_left: int = -1) -> String:
	var lines: Array = ["%s — tile effect" % display_name]
	if description != "":
		lines.append(description)
	if decay_on_trigger:
		lines.append("Goes out the moment it catches something.")
	elif games_left >= 0 and decay_games > 0:
		lines.append("Burns out in %d more %s." % [
			games_left, "game" if games_left == 1 else "games"])
	elif decay_games > 0:
		lines.append("Lasts %d %s." % [
			decay_games, "game" if decay_games == 1 else "games"])
	else:
		lines.append("Stays until something clears it.")
	for pairing in interactions.keys():
		lines.append(interaction_line(String(pairing)))
	return "\n".join(lines)

# ONE HUE FOR THE WHOLE CATEGORY. A tile effect gets the same warm accent the
# board's armed verbs use, rather than a colour of its own per tile: the
# battlefield already reads colour as THREAT TIER, and a second palette competing
# with that one would cost more than "fire is orange" buys.
const ACCENT := Color(1.0, 0.68, 0.34)

# THE HOVER CARD for this tile effect on the board — the same card an enemy, an
# item and a status get (HoverCard), rather than the grey system tooltip the
# ground used to answer with. `games_left` is the instance's own clock; -1 asks
# for the catalog reading, exactly as `tooltip_for` does.
#
# The clock is a PIP rather than a sentence: how long it has left is the one thing
# about a burning square that changes between one look and the next, and a number
# beside a ⏱ is read at a glance where "burns out in 2 more games" has to be
# actually read.
func hover_card(games_left: int = -1) -> Dictionary:
	# A tile authored with no decay reads "never burns out" whatever clock the
	# board hands it: `tile_games_left` answers 0 both for a tile that has one game
	# left and for one that never had a clock, and only the content knows which.
	var clock: String = "⏱ until something clears it"
	if decay_on_trigger:
		clock = "⏱ until it catches something"
	elif decay_games > 0:
		var left: int = games_left if games_left >= 0 else decay_games
		clock = "⏱ %d %s%s" % [left, "game" if left == 1 else "games",
			" left" if games_left >= 0 else ""]
	var pips: Array = [{"text": clock, "good": true}]

	var lines: Array = []
	if description != "":
		lines.append(description)
	for pairing in interactions.keys():
		lines.append(interaction_line(String(pairing)))
	return {
		"title": display_name,
		"accent": ACCENT,
		"art": image,
		"subtitle": "Tile effect  ·  on the ground, not on a body",
		"pips": pips,
		"lines": lines,
		# The unit the clock counts in, said once. A tile effect is measured in
		# GAMES rather than turns (§17) and the pip's number is meaningless to a
		# player who hasn't been told which.
		"note": "Tile effects burn down one step per game you finish.",
	}

# One authored interaction, in words. Kept here rather than in the two UI scripts
# that show it because the pairing is a rule, and a rule the player reads should
# be quoted from the content rather than paraphrased twice.
func interaction_line(pairing: String) -> String:
	var parts: PackedStringArray = pairing.split(":")
	var other: String = parts[1] if parts.size() > 1 else pairing
	var named: Resource = Data.get_unit(StringName(other)) if parts[0] == "unit" \
		else Data.get_tile(StringName(other))
	var other_name: String = named.display_name if named != null else other.capitalize()
	var outcomes: Array = interactions.get(pairing, [])
	var what: Array = []
	if outcomes.has("detonate_unit"):
		what.append("sets it off")
	if outcomes.has("remove_tile"):
		what.append("puts this out")
	if outcomes.has("remove_unit"):
		what.append("destroys it")
	return "Meeting %s %s." % [other_name, " and ".join(what)] if not what.is_empty() \
		else "Reacts with %s." % other_name
