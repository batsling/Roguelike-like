extends GutTest
# ONE BUDGET FOR THE PICTURES THE GAME KEEPS (ArtCache; the owner, 4 Dec 2026:
# "make sure memory climbing doesn't become an issue"). Content art, the copies
# made from it, costumes and hats all used to be kept for the whole session; the
# cache keeps them under one byte budget and drops the coldest. These hold the
# three things that make that safe: it stays under the budget, a dropped picture
# comes back on the next read, and a picture still on screen is not taken away.

var _budget: int

func before_each() -> void:
	_budget = ArtCache.budget
	ArtCache.clear()

func after_each() -> void:
	ArtCache.budget = _budget
	ArtCache.clear()

# Three item pictures that exist, smallest first.
func _paths(n: int) -> Array:
	var out: Array = []
	for f in DirAccess.get_files_at("res://images2.0/items/"):
		f = f.trim_suffix(".import").trim_suffix(".remap")
		if f.ends_with(".png") and not out.has("res://images2.0/items/" + f):
			out.append("res://images2.0/items/" + f)
		if out.size() >= n:
			break
	return out

func test_a_picture_read_again_is_the_one_kept() -> void:
	var path: String = _paths(1)[0]
	var first: Texture2D = ArtCache.load_art(path)
	assert_not_null(first)
	assert_same(ArtCache.load_art(path), first, "kept, not loaded twice")
	assert_eq(ArtCache.held_bytes(), ArtCache.bytes_of(first))

func test_over_the_budget_the_coldest_picture_is_dropped() -> void:
	var paths: Array = _paths(3)
	var sizes: Array = paths.map(func(p): return ArtCache.bytes_of(load(p)))
	# Room for the newest two, not all three.
	ArtCache.budget = int(sizes[1]) + int(sizes[2])
	for p in paths:
		ArtCache.load_art(p)
	assert_lte(ArtCache.held_bytes(), ArtCache.budget, "under the budget")
	assert_eq(ArtCache.count(), 2, "the coldest went")
	assert_null(ArtCache.fetch(paths[0]), "and it was the first one read")
	assert_not_null(ArtCache.fetch(paths[2]), "the newest stays")

func test_reading_a_picture_makes_it_the_warmest() -> void:
	var paths: Array = _paths(3)
	var sizes: Array = paths.map(func(p): return ArtCache.bytes_of(load(p)))
	ArtCache.budget = int(sizes[0]) + int(sizes[2])
	ArtCache.load_art(paths[0])
	ArtCache.load_art(paths[1])
	ArtCache.load_art(paths[0])          # read again: now newer than the second
	ArtCache.load_art(paths[2])
	assert_not_null(ArtCache.fetch(paths[0]), "the one read again stays")
	assert_null(ArtCache.fetch(paths[1]), "the one not read since goes")

# Dropping is not destroying: whatever still shows the picture keeps it, and the
# next read hands back that same picture rather than a second copy of it.
func test_a_dropped_picture_on_screen_is_the_one_read_back() -> void:
	var paths: Array = _paths(2)
	var on_screen := TextureRect.new()
	on_screen.texture = ArtCache.load_art(paths[0])
	ArtCache.budget = 1                  # everything but the newest goes
	ArtCache.load_art(paths[1])
	assert_null(ArtCache.fetch(paths[0]), "dropped from the cache")
	assert_true(is_instance_valid(on_screen.texture), "still showing")
	assert_same(ArtCache.load_art(paths[0]), on_screen.texture, "and read back as itself")
	on_screen.free()

# A content picture read after it was dropped simply loads again.
func test_an_enemy_s_picture_comes_back_after_being_dropped() -> void:
	var enemy: GoalEnemyData = null
	for e in Data.all_goal_enemies():
		if (e as GoalEnemyData).image_path != "":
			enemy = e
			break
	if enemy == null:
		pending("the roster has no enemy with art")
		return
	var art: Texture2D = enemy.image
	assert_not_null(art)
	ArtCache.clear()
	assert_not_null(enemy.image, "loaded again on the next read")
	assert_eq(enemy.image.resource_path, art.resource_path, "the same picture")

# A picture ASSIGNED in code is the resource's own — a null included, so an enemy
# built without art stays without it whatever its path says.
func test_a_picture_assigned_in_code_is_not_the_cache_s() -> void:
	var path: String = _paths(1)[0]
	var e := GoalEnemyData.new()
	e.image_path = path
	e.image = null
	assert_null(e.image, "assigned none, so none")
	assert_eq(ArtCache.count(), 0, "and nothing was loaded for it")

func test_a_path_with_no_picture_is_asked_once() -> void:
	var path := "res://images2.0/items/NoSuchPicture.png"
	assert_null(ArtCache.load_art(path))
	assert_true(ArtCache.is_absent(path), "remembered as missing")
