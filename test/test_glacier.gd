extends GutTest

# BALL X PIT'S FREEZE AND GLACIER (the owner, 2 Dec 2026):
#   Freeze Ball  Common 1x1 — a ray, 1 bounce: Stun 1 and +1 Freeze to what it hits.
#                Goal "Use a ball of ice".
#   Glacier      Rare 2x2 — the same ball with Earthquake's 3x3 round each enemy it
#                hits; the 3x3 lays the FREEZE, not the hit (`stun 1 on hit,
#                freeze 1`): Stun 1 on what was struck, +1 Freeze on every enemy in
#                the 3x3. Goal "Form a structure with ice".
#   Freeze Ball + anything with "rock" (Earthquake) evolves into Glacier, the
#   Earthquake used up.

const Fixtures := preload("res://test/helpers/fixtures.gd")

var _saved_evolutions: Dictionary

func before_each() -> void:
	_saved_evolutions = GameStats.evolutions.duplicate(true)
	GameState.reset_run()
	GameLoop2.reset()
	Notifications.clear()

func after_each() -> void:
	GameState.reset_run()
	GameLoop2.reset()
	GameStats.evolutions = _saved_evolutions
	GameStats.save_data()

func _freeze_of(inst: int) -> int:
	return GameLoop2.entry_status_stacks(GameLoop2.entry_for(inst), &"freeze")

func _stun_of(inst: int) -> int:
	return GameLoop2.stun_stacks(GameLoop2.entry_for(inst))

# Fire `id` at `aim` and say which bodies the ray itself struck.
func _fire(id: StringName, aim: Vector2i) -> Array:
	var w: WeaponData = Data.get_weapon(id)
	var struck: Array = WeaponSystem.struck_instances(RayAim.trace(aim, w.bounce), aim)
	WeaponSystem.swing(WeaponSystem.new_entry(w, false), {"target": aim})
	return struck

# --- the data ---------------------------------------------------------------------

func test_the_two_balls_are_rays_with_one_bounce() -> void:
	var f: WeaponData = Data.get_weapon(&"freeze_ball")
	var g: WeaponData = Data.get_weapon(&"glacier")
	assert_eq([f.rarity, f.size, f.aim, f.bounce, f.area, f.stun, f.statuses],
		["Common", Vector2i(1, 1), "ray", 1, "cell", 1, {"freeze": 1}])
	assert_eq([g.rarity, g.size, g.aim, g.bounce, g.area, g.stun, g.statuses],
		["Rare", Vector2i(2, 2), "ray", 1, "3x3", 1, {"freeze": 1}])
	assert_false(f.stun_on_hit)
	assert_true(g.stun_on_hit, "Glacier's Stun is the hit's; the 3x3 lays the Freeze")
	assert_eq(f.goal, "Use a ball of ice")
	assert_eq(g.goal, "Form a structure with ice")

func test_the_card_says_where_each_lands() -> void:
	var text: String = LootSystem.weapon_description(
		WeaponSystem.new_entry(Data.get_weapon(&"glacier"), false))
	assert_string_contains(text, "1 Stun to every enemy it hits, and 1 Freeze to every "
		+ "enemy in a 3x3 square round each")

# --- the swing ----------------------------------------------------------------------

func test_freeze_ball_stuns_and_freezes_what_it_hits() -> void:
	var a: int = Fixtures.body(Vector2i(2, 2))
	var b: int = Fixtures.body(Vector2i(3, 3))
	var struck: Array = _fire(&"freeze_ball", Vector2i(2, 2))
	assert_eq(struck, [a], "the ball strikes the first body on its line")
	assert_eq([_stun_of(a), _freeze_of(a)], [1, 1])
	assert_eq([_stun_of(b), _freeze_of(b)], [0, 0], "and only that one")

func test_glacier_stuns_the_hit_and_freezes_the_3x3() -> void:
	var a: int = Fixtures.body(Vector2i(2, 2))
	var b: int = Fixtures.body(Vector2i(3, 3))
	var far: int = Fixtures.body(Vector2i(4, 0))
	var struck: Array = _fire(&"glacier", Vector2i(2, 2))
	assert_eq(struck, [a])
	assert_eq([_stun_of(a), _freeze_of(a)], [1, 1], "the struck body: Stun 1 and Freeze 1, once")
	assert_eq([_stun_of(b), _freeze_of(b)], [0, 1], "its neighbour: the Freeze, not the hit")
	assert_eq([_stun_of(far), _freeze_of(far)], [0, 0], "outside the 3x3: nothing")

# --- the evolution -----------------------------------------------------------------

func test_freeze_ball_and_earthquake_make_glacier_and_the_earthquake_goes() -> void:
	var ball: Dictionary = WeaponSystem.new_entry(Data.get_weapon(&"freeze_ball"), false)
	assert_true(GameState.take_loot_entry_at(ball, 0))
	var quake: Dictionary = WeaponSystem.new_entry(Data.get_weapon(&"earthquake"), false)
	assert_true(GameState.take_loot_entry_at(quake, 1), "Earthquake (2x2) fits at 1")
	ball = Fixtures.at(0)
	var ready: Array = WeaponSystem.evolutions_ready(ball).filter(
		func(r): return (r["evo"] as EvolutionData).result == &"glacier")
	assert_eq(ready.size(), 1, "the rock answers the requirement")
	var grown: Dictionary = WeaponSystem.evolve(Fixtures.index_of(ball), ready[0]["evo"],
		ready[0]["candidates"])
	assert_eq(grown.get("id"), &"glacier")
	var ids: Array = GameState.loot_items.map(func(e): return StringName(e.get("id", "")))
	assert_false(ids.has(&"earthquake"), "the Earthquake is used up")
	assert_false(ids.has(&"freeze_ball"))
	assert_true(ids.has(&"glacier"))

func test_freeze_ball_alone_cannot_evolve() -> void:
	var ball: Dictionary = WeaponSystem.new_entry(Data.get_weapon(&"freeze_ball"), false)
	assert_true(GameState.take_loot_entry_at(ball, 0))
	assert_true(WeaponSystem.evolutions_ready(Fixtures.at(0)).is_empty())
