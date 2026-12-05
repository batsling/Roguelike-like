---
name: verify
description: Run this Godot project's real scenes headless-with-display and capture screenshots to verify gameplay changes at runtime.
---

# Verifying gameplay changes in this repo

Godot binary: `/root/.local/godot/godot` (4.6), also on `PATH`. GUT unit tests
are CI's job — verification means running the real scenes and observing.

## Recipe

1. Write a temporary driver scene (**never commit it**):
   - `test/_verify_driver.gd` — `extends Node`; in `_ready()` instantiate the real
     scene, drive it through the same public methods the UI calls, print
     `VERIFY PASS/FAIL` lines, `get_tree().quit(fails)`.
   - `test/_verify_driver.tscn` — a one-node scene with that script attached
     (autoloads only run when launching a scene, NOT with `--script`).
2. Run it under Xvfb so real frames render and screenshots work:

   ```bash
   xvfb-run -a godot --path . --rendering-driver opengl3 \
       --resolution 1280x720 res://test/_verify_driver.tscn
   ```

3. Screenshot: `await RenderingServer.frame_post_draw` then
   `get_viewport().get_texture().get_image().save_png(abs_path)`.
4. Delete `test/_verify_driver.gd`, `.tscn` and any `.uid` before committing.

## Scene boot cheatsheet

There are only two scenes, and the simulated combat modes are gone (the real
video game you go and play is the combat). Mirror what the GUT suites do.

- **The overworld — the game.** Instantiate
  `res://scenes/redesign2/Overworld2.tscn` and `add_child` it; `_ready` builds the
  UI and rolls the choose-your-start panel. `choose_start(0)` takes a start and
  gives the run a position — nothing else works until you do. Then drive it with
  the same methods its cards call: `pick(i)` travels, `report(goal_met)` resolves,
  and `bash_choice(i)` / `transmute_choice(i)` / `dash()` / `scramble()` are the
  board verbs. To boot on a specific character: `start_run(&"ironclad")` then
  `choose_start(0)`. See `test/test_overworld2.gd`.
- **Screens built in code** (no scene file) — construct and `add_child` directly:
  `Collection.new()`, `RewardScreen`, `TierListScreen`, `RunOverScreen`,
  `MapView`, `EventModal`. Set `set_anchors_preset(Control.PRESET_FULL_RECT)` if
  you want it to fill the viewport for a screenshot.
- **`PlaySession2.tscn`** is the text-only precursor of the overworld, kept as a
  headless harness for the loop.
- Reset between runs with `GameState.reset_run()` + `GameLoop2.reset()`. Apply a
  character with `GameState.apply_character2(Data.get_character2(&"ironclad"))` —
  note the `2`; the roster is the 2.0 set.

## Gotchas

- Give the UI ~30 `await get_tree().process_frame` before screenshotting or
  measuring layout; several screens size themselves over multiple frames.
- Game covers load lazily (`GameData.cover_path` → `cover_image` on first read),
  so a cover is only decoded once something asks for it. Reading `cover_image` in
  a driver is what makes it appear.
- Audio errors (ALSA/pulse) are noise; the dummy driver kicks in.
- Leaked-RID and orphan warnings at exit are pre-existing noise from Control-heavy
  screens, not something your change caused.

## Recipe: the loot window and a drop offer

For anything drawn on a loot tile (names, chips, charge bars). Boot the overworld
as above, then lay out the pack by hand and open it:

```gdscript
GameState.start_gear_enabled = false          # before the scene is added
# … add Overworld2, ~5 frames, ui.choose_start(0), ~10 frames …
GameState.loot_items.clear()
var sword: Dictionary = WeaponSystem.new_entry(Data.get_weapon(&"wooden_sword"), false)  # false: no hidden roll
sword["stun_bonus"] = 2                        # an upgrade (+2)
GameState.take_loot_entry_at(sword, 0)         # slot 0; a weapon is a big piece
GameState.take_loot_entry_at({"type": "card", "id": &"cleave", "rarity": "Common",
	"roll": -1, "roll_known": true}, 2)        # a known minus (cursed)
GameState.take_loot_entry_at({"type": "card", "id": &"cleave", "rarity": "Common",
	"roll": 2, "roll_known": false}, 5)        # an unknown roll (+?)
ui._loot_window.open = true
ui._refresh_items()
# ~30 frames, then screenshot. The panel's rect, for a crop: ui._loot_panel.get_global_rect()
```

A single drop offer (the modal a game pays out): `LootDropModal.open(ui, entry)`,
~30 frames, screenshot the whole viewport. `Lightning Ring` is a handy long name
for anything that clips.

Crop and enlarge for a close look rather than reading a 1280×720 shot at 1×:

```bash
python3 -c "from PIL import Image; im=Image.open('shot.png'); \
im.crop((x0,y0,x1,y1)).resize((w*3,h*3), Image.NEAREST).save('zoom.png')"
```

## Recipe: timing a screen on a real save

The test bot keeps the save of every serious finding (`user://bot_reports/…`,
see docs/architecture.md's DevTools row). To time something on it, write a
`-s` script (`extends SceneTree`) rather than a scene, load the save and build
the page. Nothing is drawn, so no Xvfb. The autoloads are not there yet in
`_initialize` but are by the first deferred call, hence the `call_deferred`:

```gdscript
func _initialize() -> void:
	call_deferred("_go")

func _go() -> void:
	var SS = root.get_node("/root/SaveSystem")
	SS._apply_save_data(SS._read_path(OS.get_environment("SAVE")))
	var ui = load("res://scenes/redesign2/Overworld2.tscn").instantiate()
	root.add_child(ui)
	for i in 20:
		await process_frame
	# time ui._populate_play_panel(), ui._refresh(), … — then quit()
```

```bash
SAVE=/path/to/finding.json XDG_DATA_HOME=/tmp/some_empty_dir \
	godot --headless --path . -s /path/to/probe.gd
```

`XDG_DATA_HOME` pointed at a scratch folder keeps the probe off the real
profile. Three things, each of which cost a wrong measurement once:

- **Never name a game class (`WeaponSystem`, `LootGrid`, …) in a `-s` script.**
  It is compiled before the autoloads exist, so the class fails to compile
  ("Identifier not found: Data") and every later call into it is a "Nonexistent
  function" error — the probe then times a function that returned at once. Reach
  autoloads with `root.get_node("/root/…")` and scripts with `load(path)`.
- **A lambda captures a local BY VALUE.** `func(): found = x()` inside a timing
  helper leaves the outer `found` empty; use `found.append_array(x())`.
- **One run is noise.** The same rebuild measured 280–430 ms run to run. Take
  the median of ten after two warm-ups, and compare before/after alternately
  (`git stash push <files>` between runs), not one of each.
