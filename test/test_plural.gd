extends GutTest

# Plural: a count and its noun, agreeing. "1 drop(s)", "1 games" and "1 x 1 — 1
# cells of the board" all shipped before it existed.

func test_one_is_singular() -> void:
	assert_eq(Plural.count(1, "drop"), "1 drop")
	assert_eq(Plural.word(1, "game"), "game")

func test_everything_else_is_plural() -> void:
	assert_eq(Plural.count(0, "drop"), "0 drops")
	assert_eq(Plural.count(3, "drop"), "3 drops")
	assert_eq(Plural.word(2, "game"), "games")

func test_an_irregular_plural_is_given() -> void:
	assert_eq(Plural.count(1, "piece of loot", "pieces of loot"), "1 piece of loot")
	assert_eq(Plural.count(2, "piece of loot", "pieces of loot"), "2 pieces of loot")

# The in-run event button and the Collection both name a gated resource through
# EventSystem.gate_stat_name, so "Needs 1 Bomb" is said the same way in both.
func test_a_gate_on_one_of_something_says_one() -> void:
	assert_eq(EventSystem.gate_stat_name("bombs", 1), "Bomb")
	assert_eq(EventSystem.gate_stat_name("bombs", 2), "Bombs")
	assert_eq(EventSystem.gate_stat_name("gold", 1), "Gold")

func test_a_scroll_that_forgets_one_piece_says_one() -> void:
	var one: String = ScrollSystem.op_text({"op": "forget", "count": 1, "kind": "loot"})
	assert_eq(one, "Forget 1 random identified piece of loot.")
	var two: String = ScrollSystem.op_text({"op": "forget", "count": 2, "kind": "scroll"})
	assert_eq(two, "Forget 2 random identified scrolls.")
	var ident: String = ScrollSystem.op_text({"op": "identify_loot", "count": 1})
	assert_eq(ident, "Choose 1 carried piece of loot to identify.")

func test_an_evolution_that_needs_one_thing_reads_as_a_phrase() -> void:
	for evo in Data.all_evolutions():
		if evo is EvolutionData and evo.need_id == &"" and evo.need_count == 1:
			assert_true(WeaponSystem.need_words(evo).begins_with("an item or loot"),
				WeaponSystem.need_words(evo))
			return
	pending("no one-thing tag evolution in the data")

# A sentence whose VERB agrees as well as its noun. The wand's unit lines pluralised
# only the noun, so two kills read "2 units dies where it stands".
func test_a_wand_line_agrees_its_verb() -> void:
	var line: Array = WandSystem.UNIT_LINES["kill"]
	assert_eq(Plural.word(1, line[0], line[1]) % Plural.count(1, "unit"), "1 unit dies where it stands.")
	assert_eq(Plural.word(2, line[0], line[1]) % Plural.count(2, "unit"), "2 units die where they stand.")
	for verb in WandSystem.UNIT_LINES:
		assert_eq((WandSystem.UNIT_LINES[verb] as Array).size(), 2, "%s has a line for one and for many" % verb)

# THE RULE ABOVE, HELD (3 Dec 2026). Plural's header says every line that prints a
# number of something goes through it rather than tacking on an `s`, and a sweep
# found 90 lines in 35 files that tacked one on anyway — written after Plural, by
# hand, each a fresh chance at "1 games" or "2 units dies". They all go through it
# now; this reads the source so the next one is caught by the commit that adds it,
# the way test_design_tokens holds the type scale.
func test_no_line_hand_rolls_a_plural() -> void:
	var hand := RegEx.create_from_string('"" if [^\\n]+ == 1 else "s"|"s" if [^\\n]+ != 1 else ""')
	var files: Array = []
	_collect_scripts("res://scripts", files)
	assert_gt(files.size(), 100, "walked the source")
	var bad: Array = []
	for path in files:
		var lines: PackedStringArray = FileAccess.get_file_as_string(path).split("\n")
		for i in range(lines.size()):
			if not lines[i].strip_edges().begins_with("#") and hand.search(lines[i]) != null:
				bad.append("%s:%d" % [path.get_file(), i + 1])
	assert_eq(bad, [], "use Plural.count / Plural.word, not a hand-rolled `s`: %s" % str(bad))

func _collect_scripts(dir_path: String, out: Array) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while name != "":
		if not name.begins_with("."):
			var full: String = dir_path.path_join(name)
			if dir.current_is_dir():
				_collect_scripts(full, out)
			elif name.ends_with(".gd"):
				out.append(full)
		name = dir.get_next()
	dir.list_dir_end()
