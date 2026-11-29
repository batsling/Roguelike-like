class_name UseTargets
extends RefCounted

# WHAT A USE WOULD LAND ON (the owner, 29 Nov 2026): hovering a Use button lights
# the pieces in the pack it could act on in GREEN, and when there is nothing for
# it to act on the button wears a red ✕ — so "this does nothing right now" is
# read before the press, not learned after it. Asked for on Whetstone and War
# Paint; the owner chose the other places from a list:
#
#   relics        an `upgrade_loot` on use (Whetstone, War Paint — narrowed by its
#                 `of`), Smelter's smelt (the passive pieces it could take)
#   scrolls       Enchant Weapon (weapons), Identify (unidentified pieces), Remove
#                 Curse (curses and cursed weapons) — IDENTIFIED scrolls only: an
#                 unknown one lighting its targets would say what it is
#   cards         a charge pick (Bloodletting, Offering: what has room for a
#                 charge), a destroy pick (Prepared, Nightmare: what could be
#                 destroyed), Fiend Fire's row (what in its row would burn)
#   Evolve        the pieces the evolution would use
#
# Everything here only READS the run; the glow itself is LootGrid.light_targets,
# and `attach` is the hover wiring every one of those buttons shares.
#
# A result is {applies: bool, targets: Array}. `applies` false means this use
# does not act on pack pieces at all (a potion, the D6), and the hover does
# nothing. `targets` holds pack entries, and for a charge, relics too: a relic
# counts against the ✕ even though it has no square in the pack to light.

const NO_TARGET := "✕"
const NO_TARGET_COLOR := Color(0.95, 0.30, 0.28)

static func _none() -> Dictionary:
	return {"applies": false, "targets": []}

static func _of(targets: Array) -> Dictionary:
	return {"applies": true, "targets": targets}

# Every pack entry except `self_entry`, by identity.
static func _others(list: Array, self_entry) -> Array:
	return list.filter(func(e): return not (self_entry != null and is_same(e, self_entry)))

static func _merge(into: Array, more: Array) -> void:
	for e in more:
		if not into.any(func(x): return is_same(x, e)):
			into.append(e)


# --- a relic's Use ---------------------------------------------------------------

static func for_item(item: ItemData) -> Dictionary:
	if item == null:
		return _none()
	var applies: bool = false
	var targets: Array = []
	for trig in item.triggers:
		if String(trig.get("on", "")) != "item_used":
			continue
		for eff in trig.get("effects", []):
			match String(eff.get("type", "")):
				"upgrade_loot":
					applies = true
					_merge(targets, LootUpgrade.upgradeable_of(String(eff.get("of", ""))))
				"smelt":
					applies = true
					_merge(targets, GameState.smeltable_loot())
	return {"applies": applies, "targets": targets}


# --- a pack piece's Use ------------------------------------------------------------

# The piece at pack index `index`. A Blueprint copying a piece is that piece's use
# (LootPassives.usable_copy), so it is read as the copy.
static func for_index(index: int) -> Dictionary:
	if index < 0 or index >= GameState.loot_items.size():
		return _none()
	var entry = GameState.loot_items[index]
	var copied: Dictionary = LootPassives.usable_copy(index)
	return for_entry(copied if not copied.is_empty() else entry, entry,
		GameState.loot_slot_of(index))

# `entry` is what is being used, `held` the pack piece it is (they differ only
# for a Blueprint's copy) and `slot` where it sits, for a card that reads its row.
static func for_entry(entry: Dictionary, held = null, slot: int = -1) -> Dictionary:
	if held == null:
		held = entry
	match String(entry.get("type", "")):
		"scroll":
			# An unknown scroll says nothing about what it would do — not even by
			# lighting what it would do it to.
			if not LootSystem.is_identified(entry):
				return _none()
			return _ops(_scroll_ops(entry), held, slot)
		"card":
			var card: CardData = CardSystem.data_for(entry)
			if card == null or GameState.is_curse_entry(entry):
				return _none()
			return _ops(card.effect, held, slot)
	return _none()

static func _scroll_ops(entry: Dictionary) -> Array:
	var s: ScrollData = Data.get_scroll(StringName(entry.get("id", "")))
	return s.effect if s != null else []

static func _ops(ops: Array, held, slot: int) -> Dictionary:
	var applies: bool = false
	var targets: Array = []
	for op in ops:
		if not (op is Dictionary):
			continue
		match String(op.get("op", "")):
			"enchant_weapon":
				applies = true
				_merge(targets, GameState.loot_items.filter(func(e): return WeaponSystem.is_weapon(e)))
			"identify_loot":
				applies = true
				_merge(targets, _others(LootSystem.carried_unidentified(), held))
			"remove_curse":
				applies = true
				_merge(targets, ScrollSystem.removable_curses())
				_merge(targets, ScrollSystem.cursed_weapons())
			"charge_pick":
				applies = true
				_merge(targets, GameState.chargeable_things().filter(
					func(t): return GameState.charge_thing_room(t) > 0))
			"destroy_pick", "nightmare":
				applies = true
				_merge(targets, _others(GameState.loot_items, held).filter(
					func(e): return GameState.can_destroy(e)))
			"destroy_row":
				applies = true
				if slot >= 0:
					_merge(targets, _others(CardSystem.pieces_in_row(slot), held).filter(
						func(e): return GameState.can_destroy(e)))
	return {"applies": applies, "targets": targets}


# --- Evolve ------------------------------------------------------------------------

# What the evolutions the piece can take right now would use: every candidate of
# every ready one (WeaponSystem.evolutions_ready). A relic among them has no square
# to light, and is still a target.
static func for_evolve(entry) -> Dictionary:
	var targets: Array = []
	for ready in WeaponSystem.evolutions_ready(entry):
		for c in ready["candidates"]:
			_merge(targets, [c["item"] if String(c.get("kind", "")) == "item" else c["entry"]])
	return {"applies": true, "targets": targets}


# --- the hover ---------------------------------------------------------------------

# Wire `button`'s hover: `compute` returns a result as above, `grid` is the pack's
# LootGrid (or null when no pack is on screen — the ✕ still shows). Read on every
# hover rather than once, since the pack changes under a button that stays.
static func attach(button: Control, compute: Callable, grid) -> void:
	button.mouse_entered.connect(func() -> void: show(button, compute.call(), grid))
	button.mouse_exited.connect(func() -> void: hide(button, grid))

static func show(button: Control, result: Dictionary, grid) -> void:
	hide(button, grid)
	if not bool(result.get("applies", false)):
		return
	var targets: Array = result.get("targets", [])
	if targets.is_empty():
		# The ✕ TAKES THE WORD'S PLACE rather than sitting over it: the relic strip's
		# Use is 12px tall, and a mark any bigger than the word was cut off by the
		# strip above it. The word comes back on the way out.
		if button is Button:
			button.set_meta(&"use_word", (button as Button).text)
			(button as Button).text = ""
		button.add_child(no_target_mark())
		return
	for g in _grids(button, grid):
		g.light_targets(targets)

static func hide(button: Control, grid) -> void:
	var old: Node = button.get_node_or_null(^"NoTarget")
	if old != null:
		button.remove_child(old)
		old.queue_free()
	if button.has_meta(&"use_word") and button is Button:
		(button as Button).text = String(button.get_meta(&"use_word"))
		button.remove_meta(&"use_word")
	for g in _grids(button, grid):
		g.clear_influence()

# The pack grid named, or — for a button outside one (the relic strip) — every
# pack on screen.
static func _grids(button: Control, grid) -> Array:
	if grid != null:
		return [grid] if is_instance_valid(grid) and grid.has_method("light_targets") else []
	if not button.is_inside_tree():
		return []
	return button.get_tree().get_nodes_in_group(LootGrid.GROUP).filter(
		func(g): return is_instance_valid(g) and (g as CanvasItem).is_visible_in_tree())

# The red ✕ laid over a button with nothing to act on.
static func no_target_mark() -> Label:
	var x := Label.new()
	x.name = "NoTarget"
	x.text = NO_TARGET
	x.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# The symbol font sits low in a line this short; lifted to the button's middle.
	x.offset_top = -3
	x.offset_bottom = -3
	x.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	x.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	x.mouse_filter = Control.MOUSE_FILTER_IGNORE
	x.add_theme_font_size_override("font_size", UITheme.FONT_BODY)
	x.add_theme_color_override("font_color", NO_TARGET_COLOR)
	x.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	x.add_theme_constant_override("outline_size", 2)
	x.tooltip_text = "Nothing for it to act on right now."
	return x
