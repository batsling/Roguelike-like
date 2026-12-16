extends GutTest

# The type scale, the spacing scale and the z-order are systems, and a system
# nobody checks goes back to being a pile of integers.
#
# `UITheme` had a thorough colour system and nothing for the other two axes, so
# every font size and every gap was typed at its call site: 25 distinct font
# sizes across the project (105 uses of `12`, 71 of `11`, 62 of `13` — three
# sizes doing one job), ~20 distinct separations, and eleven CanvasLayer numbers
# spread over ten files describing one global invariant. The scales name the
# values that were already in use, so nothing moved; what has to stay true is
# that the screens which HAVE been migrated do not quietly drift back.
#
# Read the source rather than the running tree, the same way
# `test_display_settings.gd` checks the glyph coverage: a literal typed into a
# layout function is a source fact, and it is caught here rather than by someone
# noticing that this screen's 13 is that screen's 12.

# THE TWO AXES MIGRATE SEPARATELY, so they get a list each.
#
# Fonts and gaps are not the same job. A font size is a free rename — the type
# scale holds the values already in use, so naming one moves nothing. A gap is
# not: several on the run screens are load-bearing to the pixel against a 720p
# budget with single digits to spare, so each one has to be READ before it is
# named. Fonts are therefore done project-wide and gaps are still per-screen,
# and a single `MIGRATED` list could not say that — adding a file to it to lock
# in its fonts would have demanded its gaps in the same commit.
#
# Every screen in the project that sets a font size in code. The list is the
# migration's own record of itself: a file here cannot drift back to a literal.
const MIGRATED_FONTS := [
	"res://scripts/runtime/LiveNumbers.gd",
	"res://scripts/runtime/UseTargets.gd",
	"res://scripts/ui/TagEditor.gd",
	"res://scripts/autoload/Cosmetics.gd",
	"res://scripts/menu/CustomizeScreen.gd",
	"res://scripts/ui/AchievementsScreen.gd",
	"res://scripts/dev/DevPanel.gd",
	"res://scripts/dev/PlayBot.gd",
	"res://scripts/menu/CharacterPicker.gd",
	"res://scripts/menu/PlayerPicker.gd",
	"res://scripts/menu/CustomRunScreen.gd",
	"res://scripts/menu/MainMenu.gd",
	"res://scripts/menu/ProfilePicker.gd",
	"res://scripts/menu/StartPicker.gd",
	"res://scripts/redesign2/BattlefieldView.gd",
	"res://scripts/redesign2/CharacterBadge.gd",
	"res://scripts/redesign2/BossNoticeModal.gd",
	"res://scripts/redesign2/MaskChoiceModal.gd",
	"res://scripts/redesign2/LocationChip.gd",
	"res://scripts/redesign2/LocationPopup.gd",
	"res://scripts/redesign2/CampScreen.gd",
	"res://scripts/redesign2/SmeltChoiceModal.gd",
	"res://scripts/redesign2/CompletedGoalsPanel.gd",
	"res://scripts/redesign2/DashFilterBar.gd",
	"res://scripts/redesign2/DragPackPanel.gd",
	"res://scripts/redesign2/EnemyInfoCard.gd",
	"res://scripts/redesign2/EventModal2.gd",
	"res://scripts/redesign2/GameChoiceModal.gd",
	"res://scripts/redesign2/FullInventory.gd",
	"res://scripts/redesign2/GraveyardPanel.gd",
	"res://scripts/redesign2/ItemDropModal.gd",
	"res://scripts/redesign2/ItemInfoCard.gd",
	"res://scripts/redesign2/LootDiscoveries.gd",
	"res://scripts/redesign2/LootDropModal.gd",
	"res://scripts/redesign2/LootGrid.gd",
	"res://scripts/redesign2/LootTrash.gd",
	"res://scripts/redesign2/LootUseModal.gd",
	"res://scripts/redesign2/LootWindow.gd",
	"res://scripts/redesign2/OwnedPick.gd",
	"res://scripts/redesign2/ObjectCard.gd",
	"res://scripts/redesign2/ObjectPanel2.gd",
	"res://scripts/redesign2/OfferingCards.gd",
	"res://scripts/redesign2/Overworld2.gd",
	"res://scripts/redesign2/PackStrip.gd",
	"res://scripts/redesign2/RunLogScreen.gd",
	"res://scripts/redesign2/PlaySession2.gd",
	"res://scripts/redesign2/PostCombatScreen.gd",
	"res://scripts/redesign2/ReportChecklist.gd",
	"res://scripts/redesign2/RouteLadder.gd",
	"res://scripts/redesign2/RunMapModal.gd",
	"res://scripts/redesign2/RunOverScreen.gd",
	"res://scripts/redesign2/DeathCard.gd",
	"res://scripts/redesign2/CollapseScreen.gd",
	"res://scripts/redesign2/ShopModal2.gd",
	"res://scripts/redesign2/ShopPanel2.gd",
	"res://scripts/ui/MapView.gd",
	"res://scripts/ui/GameProfile.gd",
	"res://scripts/ui/Collection.gd",
	"res://scripts/ui/CountStepper.gd",
	"res://scripts/ui/LogoProgress.gd",
	"res://scripts/ui/ConfirmPanel.gd",
	"res://scripts/ui/EnemyNoteModal.gd",
	"res://scripts/ui/HoverCard.gd",
	"res://scripts/ui/HowToPlayScreen.gd",
	"res://scripts/ui/Keywords.gd",
	"res://scripts/ui/NotificationToasts.gd",
	"res://scripts/redesign2/ReportSummary.gd",
	"res://scripts/redesign2/RankRewardPage.gd",
	"res://scripts/ui/RewardWheel.gd",
	"res://scripts/redesign2/XpPopup.gd",
	"res://scripts/ui/RateGameModal.gd",
	"res://scripts/ui/RadioScreen.gd",
	"res://scripts/ui/RankBadge.gd",
	"res://scripts/ui/ProofView.gd",
	"res://scripts/ui/RankFill.gd",
	"res://scripts/ui/RadioMiniPlayer.gd",
	"res://scripts/ui/GoalsBeatenView.gd",
	"res://scripts/ui/RewardScreen.gd",
	"res://scripts/ui/RunHistoryScreen.gd",
	"res://scripts/ui/SettingsModal.gd",
	"res://scripts/ui/StatRow.gd",
	"res://scripts/ui/TierListScreen.gd",
	"res://scripts/ui/UITheme.gd",
]

# Every screen that sets a gap in code — the list is asserted COMPLETE, like the
# fonts' (test_every_screen_that_sets_a_gap_is_on_the_gap_list). It was the nine
# run screens under the 720p budget; the rest came on in one value-preserving
# pass that renamed every literal holding exactly a step's value and moved
# nothing (each changed line was read back with the step swapped for its number
# and matched the original byte for byte).
const MIGRATED_GAPS := [
	"res://scripts/menu/CustomizeScreen.gd",
	"res://scripts/ui/AchievementsScreen.gd",
	"res://scripts/ui/TagEditor.gd",
	"res://scripts/dev/DevPanel.gd",
	"res://scripts/dev/PlayBot.gd",
	"res://scripts/menu/CharacterPicker.gd",
	"res://scripts/menu/PlayerPicker.gd",
	"res://scripts/menu/CustomRunScreen.gd",
	"res://scripts/menu/MainMenu.gd",
	"res://scripts/menu/ProfilePicker.gd",
	"res://scripts/menu/StartPicker.gd",
	"res://scripts/redesign2/BattlefieldView.gd",
	"res://scripts/redesign2/CharacterBadge.gd",
	"res://scripts/redesign2/BossNoticeModal.gd",
	"res://scripts/redesign2/MaskChoiceModal.gd",
	"res://scripts/redesign2/LocationChip.gd",
	"res://scripts/redesign2/LocationPopup.gd",
	"res://scripts/redesign2/CampScreen.gd",
	"res://scripts/redesign2/SmeltChoiceModal.gd",
	"res://scripts/redesign2/CompletedGoalsPanel.gd",
	"res://scripts/redesign2/DashFilterBar.gd",
	"res://scripts/redesign2/DragPackPanel.gd",
	"res://scripts/redesign2/EnemyInfoCard.gd",
	"res://scripts/redesign2/EventModal2.gd",
	"res://scripts/redesign2/GameChoiceModal.gd",
	"res://scripts/redesign2/FullInventory.gd",
	"res://scripts/redesign2/GraveyardPanel.gd",
	"res://scripts/redesign2/ItemDropModal.gd",
	"res://scripts/redesign2/ItemInfoCard.gd",
	"res://scripts/redesign2/LootDiscoveries.gd",
	"res://scripts/redesign2/LootDropModal.gd",
	"res://scripts/redesign2/LootGrid.gd",
	"res://scripts/redesign2/LootTrash.gd",
	"res://scripts/redesign2/LootUseModal.gd",
	"res://scripts/redesign2/LootWindow.gd",
	"res://scripts/redesign2/OwnedPick.gd",
	"res://scripts/redesign2/ObjectCard.gd",
	"res://scripts/redesign2/ObjectPanel2.gd",
	"res://scripts/redesign2/OfferingCards.gd",
	"res://scripts/redesign2/Overworld2.gd",
	"res://scripts/redesign2/PackStrip.gd",
	"res://scripts/redesign2/PlaySession2.gd",
	"res://scripts/redesign2/PostCombatScreen.gd",
	"res://scripts/redesign2/ReportChecklist.gd",
	"res://scripts/redesign2/RouteLadder.gd",
	"res://scripts/redesign2/RunLogScreen.gd",
	"res://scripts/redesign2/RunMapModal.gd",
	"res://scripts/redesign2/RunOverScreen.gd",
	"res://scripts/redesign2/DeathCard.gd",
	"res://scripts/redesign2/CollapseScreen.gd",
	"res://scripts/redesign2/ShopModal2.gd",
	"res://scripts/redesign2/ShopPanel2.gd",
	"res://scripts/ui/MapView.gd",
	"res://scripts/ui/GameProfile.gd",
	"res://scripts/ui/Collection.gd",
	"res://scripts/ui/CountStepper.gd",
	"res://scripts/ui/LogoProgress.gd",
	"res://scripts/ui/ConfirmPanel.gd",
	"res://scripts/ui/EnemyNoteModal.gd",
	"res://scripts/ui/HoverCard.gd",
	"res://scripts/ui/HowToPlayScreen.gd",
	"res://scripts/ui/Keywords.gd",
	"res://scripts/ui/NotificationToasts.gd",
	"res://scripts/redesign2/ReportSummary.gd",
	"res://scripts/redesign2/RankRewardPage.gd",
	"res://scripts/ui/RewardWheel.gd",
	"res://scripts/redesign2/XpPopup.gd",
	"res://scripts/ui/RateGameModal.gd",
	"res://scripts/ui/RadioScreen.gd",
	"res://scripts/ui/RankFill.gd",
	"res://scripts/ui/RadioMiniPlayer.gd",
	"res://scripts/ui/GoalsBeatenView.gd",
	"res://scripts/ui/RewardScreen.gd",
	"res://scripts/ui/RunHistoryScreen.gd",
	"res://scripts/ui/SettingsModal.gd",
	"res://scripts/ui/StatRow.gd",
	"res://scripts/ui/TierListScreen.gd",
	"res://scripts/ui/UITheme.gd",
	"res://scripts/ui/ProofView.gd",
]

# EMPTY, AND THAT IS THE POINT. Twenty-two font literals had no step on the type
# scale and sat here as documented exceptions: 17 (eleven uses, eight of them
# `SettingsModal` section headings), 24 (seven titles), 21 (two), 30
# (`Collection`'s title) and 34 (`RunOverScreen`'s verdict). They were left alone
# by the migration ON PURPOSE, because naming them meant CHANGING them and a
# restyle does not belong inside a rename.
#
# They have since been snapped to their nearest step as a deliberate restyle, each
# checked on the running screen rather than reasoned about: 17 -> FONT_HEAD, 21 and
# 24 -> FONT_TITLE_LG (both are titles, and 24 was equidistant between 22 and 26 —
# the tie went to the step whose comment says "a screen's title"), 30 and 34 ->
# FONT_HERO. Every font size in the project is now on the scale.
#
# Kept as an empty dict rather than deleted: it is the pressure valve for the next
# size that genuinely cannot be named, and an empty one says "there are none right
# now" where a missing one would just look like the check had been dropped.
const OFF_SCALE_FONTS := {}

# EMPTY, like OFF_SCALE_FONTS — every gap in the project is on the scale. The 57
# that sat between two steps were snapped by one rule rather than 57 taste calls:
# a value exactly between two steps goes to the SMALLER one (1->0, 3->2, 5->4,
# 7->6, 9->8, 14->12) and 18 to 16, so a snap could only take height away and
# never put a 720p page behind a scrollbar; 22 and 26, above the top step, went
# to the new GAP_BREAK (24). Every screen was captured before and after and read
# side by side, and the fit tests ran on the result.
#
# Kept as an empty dict for the reason OFF_SCALE_FONTS is: it is the pressure
# valve for the next gap that genuinely cannot be named.
const OFF_SCALE_GAPS := {}

func _source(path: String) -> String:
	return FileAccess.get_file_as_string(path)

# Every `..._override("font_size", <int>)` and `..._override("<x>separation", <int>)`
# still written as a bare number, as [line, value].
func _literals(text: String, keys: Array) -> Array:
	var out: Array = []
	var lines: PackedStringArray = text.split("\n")
	for i in range(lines.size()):
		for key in keys:
			var needle: String = '"%s", ' % key
			var at: int = lines[i].find(needle)
			if at < 0:
				continue
			var rest: String = lines[i].substr(at + needle.length())
			var digits: String = ""
			for c in rest:
				if c >= "0" and c <= "9":
					digits += c
				else:
					break
			if digits != "":
				out.append([i + 1, int(digits)])
	return out

func _check(path: String, keys: Array, what: String, off_scale: Dictionary, list_name: String) -> void:
	var allowed: Array = off_scale.get(path, [])
	var bad: Array = []
	for hit in _literals(_source(path), keys):
		if not allowed.has(int(hit[1])):
			bad.append("%s:%d uses %d" % [path.get_file(), hit[0], hit[1]])
	assert_eq(bad, [], "%s in %s comes off UITheme's scale (add it to %s with a reason if it genuinely cannot): %s"
		% [what, path.get_file(), list_name, str(bad)])

func test_the_migrated_screens_take_their_font_sizes_from_the_scale() -> void:
	for path in MIGRATED_FONTS:
		_check(path, ["font_size"], "a font size", OFF_SCALE_FONTS, "OFF_SCALE_FONTS")

func test_the_migrated_screens_take_their_gaps_from_the_scale() -> void:
	for path in MIGRATED_GAPS:
		_check(path, ["separation", "h_separation", "v_separation"], "a gap",
			OFF_SCALE_GAPS, "OFF_SCALE_GAPS")

# Every script under `scripts/` that sets a font size in code, so a NEW screen
# cannot ship with bare integers by simply not being on the list. This is the
# loophole the per-file lists had: the check only ever looked where it was told
# to. Fonts are done project-wide, so the list can be asserted complete — and
# so are gaps now; the gap list has its own guard below.
func test_every_screen_that_sets_a_font_size_is_on_the_font_list() -> void:
	var found: Array = []
	_collect_scripts("res://scripts", found)
	var missing: Array = []
	for path in found:
		if not _source(path).contains("add_theme_font_size_override"):
			continue
		if not MIGRATED_FONTS.has(path):
			missing.append(path)
	missing.sort()
	assert_eq(missing, [], "these set a font size in code but are not in MIGRATED_FONTS, "
		+ "so nothing checks them — put each on the scale and add it to the list: %s" % str(missing))

# The same completeness guard for GAPS, now that every screen is on the list: a
# new screen that types its separations cannot ship unchecked by being absent.
func test_every_screen_that_sets_a_gap_is_on_the_gap_list() -> void:
	var found: Array = []
	_collect_scripts("res://scripts", found)
	var missing: Array = []
	for path in found:
		# A literal left over, or a gap already named — either way the file sets one.
		if _literals(_source(path), ["separation", "h_separation", "v_separation"]).is_empty() \
				and not _source(path).contains('separation", UITheme.GAP'):
			continue
		if not MIGRATED_GAPS.has(path):
			missing.append(path)
	missing.sort()
	assert_eq(missing, [], "these set a gap in code but are not in MIGRATED_GAPS, "
		+ "so nothing checks them — put each on the scale and add it to the list: %s" % str(missing))

# --- surfaces ---------------------------------------------------------------

# A DARK SURFACE COMES FROM THE PALETTE. When the game went red (UITheme.PALETTES,
# 31 Oct 2026), ~45 panels, pips, pills and wells across 20 files had their own
# dark brown or blue-grey typed in, and each stayed that colour while the theme
# turned red round it. They all read UITheme's surfaces now (WELL, BG_DEEP, BG,
# PANEL, PANEL_HI, BORDER) or derive from them, so a palette change reaches every
# one; this keeps a new screen from typing its own back in.
#
# What it catches: a `Color(r, g, b[, a])` literal whose brightest channel is
# 0.36 or less and that is not strongly coloured — a surface, not a tint. Pure
# black is left alone (the dims and shadows are black on purpose).
# The ones that are dark on purpose and are NOT surfaces, each with its reason.
const OWN_DARK_COLOURS := {
	"res://scripts/menu/MainMenu.gd": ["Color(0.06, 0.02, 0.02)"],      # the vortex's own red, not the theme's
	"res://scripts/ui/MapView.gd": ["Color(0.32, 0.30, 0.28)",        # a modulate that darkens art
		"Color(0.227, 0.149, 0.078)",                                   # the parchment map's brown INK (MAP_INK), drawn on paper
		"Color(0.353, 0.239, 0.133)"],                                  # the parchment sheet's wooden FRAME line, not a surface
	"res://scripts/redesign2/RouteLadder.gd": ["Color(0.227, 0.149, 0.078)"],  # the same parchment INK as MapView's: the route is drawn on the drawn map's paper
	"res://scripts/ui/Collection.gd": ["Color(0.10, 0.16, 0.26, 0.9)",  # Steam's own blue on its button
		"Color(0.32, 0.30, 0.30)"],                                     # UNSEEN_COVER "dim": a modulate that darkens art
	"res://scripts/ui/LoadingTile.gd": ["Color(0.32, 0.32, 0.34)"],    # the owner's neutral GRAY placeholder, not a themed surface
}

func _dark_surface_literals(text: String) -> Array:
	var re := RegEx.new()
	re.compile("Color\\(\\s*([0-9.]+)\\s*,\\s*([0-9.]+)\\s*,\\s*([0-9.]+)\\s*(,\\s*[0-9.]+\\s*)?\\)")
	var out: Array = []
	var lines: PackedStringArray = text.split("\n")
	for i in range(lines.size()):
		if lines[i].strip_edges().begins_with("#"):
			continue
		for m in re.search_all(lines[i]):
			var c := Color(float(m.get_string(1)), float(m.get_string(2)), float(m.get_string(3)))
			if c.v > 0.0 and c.v <= 0.36 and c.s < 0.75:
				out.append([i + 1, m.get_string()])
	return out

func test_no_screen_types_its_own_dark_surface() -> void:
	var found: Array = []
	_collect_scripts("res://scripts", found)
	var bad: Array = []
	for path in found:
		if path == "res://scripts/ui/UITheme.gd":
			continue
		var allowed: Array = OWN_DARK_COLOURS.get(path, [])
		for hit in _dark_surface_literals(_source(path)):
			if not allowed.has(hit[1]):
				bad.append("%s:%d %s" % [path.get_file(), hit[0], hit[1]])
	assert_eq(bad, [], "a dark surface typed in by hand stays that colour whatever the palette is "
		+ "— use UITheme's WELL / BG_DEEP / BG / PANEL / PANEL_HI / BORDER, or add it to "
		+ "OWN_DARK_COLOURS with the reason it is not a surface: %s" % str(bad))

func _collect_scripts(dir_path: String, out: Array) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full: String = dir_path.path_join(name)
		if dir.current_is_dir():
			_collect_scripts(full, out)
		elif name.ends_with(".gd"):
			out.append(full)
		name = dir.get_next()
	dir.list_dir_end()

# --- the scales themselves --------------------------------------------------

func test_the_type_scale_is_ordered_and_has_no_duplicates() -> void:
	var steps: Array = [UITheme.FONT_MICRO, UITheme.FONT_TINY, UITheme.FONT_SMALL,
		UITheme.FONT_BODY, UITheme.FONT_TEXT, UITheme.FONT_LABEL, UITheme.FONT_LEAD,
		UITheme.FONT_SUB, UITheme.FONT_HEAD, UITheme.FONT_TITLE, UITheme.FONT_TITLE_LG,
		UITheme.FONT_DISPLAY, UITheme.FONT_HERO]
	for i in range(1, steps.size()):
		assert_gt(steps[i], steps[i - 1],
			"step %d (%d) is bigger than the one under it (%d)" % [i, steps[i], steps[i - 1]])

func test_the_spacing_scale_is_ordered_and_has_no_duplicates() -> void:
	var steps: Array = [UITheme.GAP_NONE, UITheme.GAP_HAIR, UITheme.GAP_TIGHT,
		UITheme.GAP_SNUG, UITheme.GAP, UITheme.GAP_WIDE, UITheme.GAP_LOOSE,
		UITheme.GAP_SECTION, UITheme.GAP_BREAK]
	for i in range(1, steps.size()):
		assert_gt(steps[i], steps[i - 1],
			"step %d (%d) is bigger than the one under it (%d)" % [i, steps[i], steps[i - 1]])

# THE MIGRATION MOVED NOTHING. The scale is the values that were already being
# used, named — so these pin the numbers themselves. A step that changes value
# changes the layout of every screen that took it, on a page fitted to 720p with
# single digits to spare, which is a decision and not a tidy-up.
func test_the_scale_still_holds_the_values_it_was_built_from() -> void:
	assert_eq(UITheme.FONT_MICRO, 9)
	assert_eq(UITheme.FONT_TINY, 10)
	assert_eq(UITheme.FONT_SMALL, 11)
	assert_eq(UITheme.FONT_BODY, 12)
	assert_eq(UITheme.FONT_TEXT, 13)
	assert_eq(UITheme.FONT_LABEL, 14)
	assert_eq(UITheme.FONT_LEAD, 15)
	assert_eq(UITheme.FONT_SUB, 16)
	assert_eq(UITheme.FONT_HEAD, 18)
	assert_eq(UITheme.FONT_TITLE, 20)
	assert_eq(UITheme.FONT_TITLE_LG, 22)
	assert_eq(UITheme.FONT_DISPLAY, 26)
	assert_eq(UITheme.FONT_HERO, 28)
	assert_eq(UITheme.GAP_NONE, 0)
	assert_eq(UITheme.GAP_HAIR, 2)
	assert_eq(UITheme.GAP_TIGHT, 4)
	assert_eq(UITheme.GAP_SNUG, 6)
	assert_eq(UITheme.GAP, 8)
	assert_eq(UITheme.GAP_WIDE, 10)
	assert_eq(UITheme.GAP_LOOSE, 12)
	assert_eq(UITheme.GAP_SECTION, 16)
	assert_eq(UITheme.GAP_BREAK, 24)

# --- the z-order ------------------------------------------------------------

# The order is the whole point of the list, and it is the thing a new entry can
# quietly break: an entry inserted at the wrong value is a screen that opens
# perfectly and is never seen. (That has happened here twice — the map above the
# haul screen, and the start screen's own two popups below it.)
func test_the_layer_registry_reads_bottom_to_top() -> void:
	var order: Array = [
		["PICK_BANNER", UITheme.Layer.PICK_BANNER], ["XP_CARD", UITheme.Layer.XP_CARD],
		["MENU_SCREEN", UITheme.Layer.MENU_SCREEN], ["DROP", UITheme.Layer.DROP],
		["EVENT", UITheme.Layer.EVENT], ["CHOICE", UITheme.Layer.CHOICE],
		["POST_COMBAT", UITheme.Layer.POST_COMBAT], ["MAP", UITheme.Layer.MAP],
		["POST_COMBAT_CARD", UITheme.Layer.POST_COMBAT_CARD],
		["CURSE", UITheme.Layer.CURSE], ["CURSE_USE", UITheme.Layer.CURSE_USE],
		["PEEK", UITheme.Layer.PEEK],
		["HEADER", UITheme.Layer.HEADER], ["START", UITheme.Layer.START],
		["START_MODAL", UITheme.Layer.START_MODAL],
		["FULL_SCREEN", UITheme.Layer.FULL_SCREEN], ["CONFIRM", UITheme.Layer.CONFIRM],
		["VERDICT", UITheme.Layer.VERDICT],
	]
	for i in range(1, order.size()):
		assert_gt(int(order[i][1]), int(order[i - 1][1]),
			"%s (%d) is above %s (%d), as the list says" % [
				order[i][0], order[i][1], order[i - 1][0], order[i - 1][1]])

# The relationships the registry exists to hold, said out loud. Each of these is
# a bug that shipped: a screen opened underneath the thing it was opened FROM.
func test_the_layers_that_have_to_outrank_each_other_do() -> void:
	assert_gt(UITheme.Layer.START, UITheme.Layer.HEADER,
		"the start screen covers the run's header, which has no run to report yet")
	assert_gt(UITheme.Layer.START_MODAL, UITheme.Layer.START,
		"and what the start screen opens lands over it, not behind it")
	assert_gt(UITheme.Layer.HEADER, UITheme.Layer.MAP,
		"Health stays readable over every gameplay modal, the map included")
	assert_gt(UITheme.Layer.PEEK, UITheme.Layer.MAP,
		"the inventory looked at mid-hop opens over the map the hop is on")
	assert_gt(UITheme.Layer.POST_COMBAT_CARD, UITheme.Layer.POST_COMBAT,
		"a card opened off the haul screen lands over it")
	assert_gt(UITheme.Layer.VERDICT, UITheme.Layer.FULL_SCREEN,
		"the run being over outranks the star chart")
	assert_gt(UITheme.Layer.CURSE, UITheme.Layer.POST_COMBAT,
		"a curse card is placed over the haul screen, which cannot take one")
	assert_gt(UITheme.Layer.CURSE, UITheme.Layer.EVENT,
		"and over the event that handed it out")
	assert_lt(UITheme.Layer.XP_CARD, UITheme.Layer.DROP,
		"the XP card and its RANK UP banner sit under every modal that asks something")

# --- the modal surface ------------------------------------------------------

# Every full-screen modal in the project sat on Color(0.10, 0.08, 0.12) — a cool
# purple-black — while every other surface in the game is the warm brown of
# UITheme.PANEL. It read as a different application's window over the top of
# this one.
func test_modals_are_drawn_on_the_themes_own_surface() -> void:
	var bg: Color = ModalScaffold.PANEL_BG
	assert_almost_eq(bg.r, UITheme.PANEL.r, 0.001, "modal red matches the theme's panel")
	assert_almost_eq(bg.g, UITheme.PANEL.g, 0.001, "modal green matches")
	assert_almost_eq(bg.b, UITheme.PANEL.b, 0.001, "modal blue matches")
	assert_gt(bg.a, 0.9, "and it is still near-opaque, so nothing bleeds through a modal")

# --- popups are on the palette too ------------------------------------------
#
# `make_theme` dressed Button, CheckBox, Panel, Label, LineEdit, OptionButton,
# the separators and the scrollbars, and never touched PopupMenu — so the run's
# `☰ Menu` came up as Godot's stock dropdown: a flat slab with a blue selection
# bar and a grey-on-grey heading, on a page of warm brown panels.
func test_the_theme_dresses_popup_menus() -> void:
	var t: Theme = UITheme.shared()
	assert_true(t.has_stylebox("panel", "PopupMenu"),
		"a dropdown is drawn on the same surface as the thing that opened it")
	var panel := t.get_stylebox("panel", "PopupMenu") as StyleBoxFlat
	assert_not_null(panel)
	if panel != null:
		assert_almost_eq(panel.bg_color.r, UITheme.PANEL.r, 0.001, "on the theme's panel colour")
		assert_almost_eq(panel.bg_color.g, UITheme.PANEL.g, 0.001, "")
		assert_almost_eq(panel.bg_color.b, UITheme.PANEL.b, 0.001, "")
	assert_eq(t.get_color("font_color", "PopupMenu"), UITheme.TEXT, "parchment text")
	assert_eq(t.get_color("font_hover_color", "PopupMenu"), UITheme.GOLD, "gold on hover, like a button")
	# A LABELLED separator is a group heading, so it is drawn as one rather than in
	# the same colour as the items under it.
	assert_eq(t.get_color("font_separator_color", "PopupMenu"), UITheme.ACCENT,
		"and a group heading is the accent, not another item")

# --- every dropdown in the project looks like every other one ---------------
#
# There are thirteen `OptionButton`s across six screens — the Collection's type
# and record filters on three tabs, the Atlas's mode and region pickers, Custom
# Run's four filter columns, the Dash panel's type filter, and Settings' display,
# window-size and audio lists — plus the run's `☰ Menu`. They are all drawn by
# the theme's `OptionButton` and `PopupMenu` entries, which is the only reason
# they agree; a screen that reaches for its own stylebox is a dropdown that stops
# matching the other twelve.

const DROPDOWN_SCREENS := [
	"res://scripts/ui/Collection.gd",
	"res://scripts/ui/SettingsModal.gd",
	"res://scripts/ui/MapView.gd",
	"res://scripts/menu/CustomRunScreen.gd",
	"res://scripts/redesign2/DashFilterBar.gd",
]

# A font size is a legitimate per-screen choice — the Dash panel's filter sits on
# the 720p-budgeted page and takes FONT_BODY where a menu screen can afford the
# theme's default. A COLOUR or a STYLEBOX is not: that is the palette, and the
# palette is the theme's.
func test_no_screen_repaints_its_own_dropdown() -> void:
	var bad: Array = []
	for path in DROPDOWN_SCREENS:
		var lines: PackedStringArray = FileAccess.get_file_as_string(path).split("\n")
		for i in range(lines.size()):
			if not lines[i].contains("OptionButton.new()"):
				continue
			# The name it was bound to, so the scan follows THAT variable rather
			# than any override happening to sit nearby.
			var name: String = lines[i].strip_edges().split(" ")[1]
			for j in range(i + 1, mini(i + 12, lines.size())):
				var l: String = lines[j]
				if not l.contains(name + "."):
					continue
				if l.contains("add_theme_stylebox_override") or l.contains("add_theme_color_override"):
					bad.append("%s:%d repaints %s" % [path.get_file(), j + 1, name])
	assert_eq(bad, [], "dropdowns take their palette from the theme, not from the screen: %s" % str(bad))

# The mark on a chosen row. Godot's stock pair is drawn for a light theme — the
# same reason the CheckBox icons were replaced — so on these panels the ticked
# one was a pale ring and the UNTICKED one a faint dark square, which put a
# smudge on every row of every dropdown and left the selected one barely
# distinguishable from the rest.
func test_a_dropdown_marks_its_selection_and_nothing_else() -> void:
	var t: Theme = UITheme.shared()
	for on_name in ["checked", "radio_checked"]:
		assert_true(t.has_icon(on_name, "PopupMenu"), "%s is drawn by the theme" % on_name)
	for off_name in ["unchecked", "radio_unchecked"]:
		assert_true(t.has_icon(off_name, "PopupMenu"), "%s is drawn by the theme" % off_name)
	# Chosen: a solid accent dot in the middle. Unchosen: nothing at all — a
	# dropdown is a list of things you could pick, not a set of boxes to answer.
	var on_img: Image = t.get_icon("radio_checked", "PopupMenu").get_image()
	var off_img: Image = t.get_icon("radio_unchecked", "PopupMenu").get_image()
	var mid := Vector2i(on_img.get_width() / 2, on_img.get_height() / 2)
	assert_gt(on_img.get_pixelv(mid).a, 0.9, "the chosen row wears a solid mark")
	assert_almost_eq(on_img.get_pixelv(mid).r, UITheme.ACCENT.r, 0.02, "in the accent")
	assert_eq(off_img.get_pixelv(mid).a, 0.0, "and an unchosen row wears nothing")

# A TICKED CHECKBOX UNDER THE MOUSE draws `hover_pressed`. Unset, it fell back to
# Godot's stock stylebox, whose 4 px margin pushed the label right inside a box
# sized without it and cut its last letter off while hovered (Customization's
# Title Letters, 26 Nov 2026). It pads the label exactly as `normal` does — and
# the fix moved nothing else: a CheckBox is the height it always was.
func test_a_ticked_checkbox_under_the_mouse_pads_like_normal() -> void:
	var t: Theme = UITheme.shared()
	assert_true(t.has_stylebox("hover_pressed", "CheckBox"), "the theme sets it")
	var normal: StyleBox = t.get_stylebox("normal", "CheckBox")
	var hp: StyleBox = t.get_stylebox("hover_pressed", "CheckBox")
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		assert_eq(hp.get_margin(side), normal.get_margin(side), "side %d" % side)
	var c := CheckBox.new()
	c.text = "20 Minutes Till Dawn"
	c.theme = t
	add_child_autofree(c)
	var before: Theme = t.duplicate()
	before.clear_stylebox("hover_pressed", "CheckBox")
	var old := CheckBox.new()
	old.text = c.text
	old.theme = before
	add_child_autofree(old)
	assert_eq(c.get_combined_minimum_size(), old.get_combined_minimum_size(),
		"the same size as before the fix")
