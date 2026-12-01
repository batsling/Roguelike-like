#!/usr/bin/env python3
"""
The item Effect-column DSL: parses the `items` sheet of tools/Roguelikes.xlsx
into the ItemData fields Godot consumes (triggers, card_grants, stat_bonuses,
scaling, weapon / verification, perfect, and the long tail of one-off flags),
and writes ItemData .tres. A library, not a generator: `generate_item2_tres.py`
runs it into data/items2.0/, and the card, bag, trinket, weapon, evolution,
location and shopkeeper generators borrow its parsers and writers.

(It was `generate_item_tres.py` until 25 Oct 2026, when the pre-2.0 `itemsold`
sheet's output, data/items/, was deleted; its own run is gone with it.)

Effect DSL (one item = `clause; clause; ...`, paren/bracket aware):
  passive:        passive: +3 strength, -2 discovery        -> stat_bonuses
  passive status: passive_status: speed 3                   -> status_bonuses
                  passive_status: strength 3, speed 1 while hp<=2
                                                            -> status_bonuses + status_condition
                  (stacks held up by the slot — gone when the item is)
  trigger:        combat_start: +10 block (self)            -> triggers[{on, effects}]
                  enemy_killed: 50% chance +2 hp
                  card_played if_type=attack: counter key=attacks_total every=10 -> gain_energy 1
                  turn_started if_turn=3: +18 block (self)
                  run_lost if_goals=0: gain_stat shields 1
                  item_used: one_of gain_gold 1 | gain_hp 1 | gain_loot 1
  card grant:     card_grant if_tag=strike: +1 bruise (enemy)
  scaling:        scaling: +1 strength per 20 max_hp
  weapon:         weapon: barrel; verify: <question> => <increment effects>
  perfect:        perfect: gain_hp 5          (perfect_effects)
                  perfect: verify ... => 50% ... (perfect_save_chance)
  flags / misc:   status_amplify:, attack_damage_bonus:, upgrade_card_types:,
                  stat_mirror:, stat_floor:, stat_gain_bonus:, negate_lethal:,
                  reroll_low_rarity:, carries_leftover_energy:,
                  lower_hp_damage_mult:, gold_spend_stat_per=N, level_up:,
                  charged (charge_cost N),
                  bomb_cardinal, bomb_tile <tile>, death_tile <tile>,
                  grid_grow, grid_length, front_column_slow [N], hide_spawns,
                  spawn_status <status> N, loot_multiplier: N, heal_multiplier: N,
                  gold_per_enemy: N, shop_discount: N, boss_chest_bonus: N,
                  base_chest_bonus: N, link_loot, duplicate_items,
                  pills_positive, echo_loot N,
                  reroll_enemies, destroy_on_damage.

Columns consumed beyond the DSL: `tags` (what the item is about) and `pools`
(where it is drawn from — `shop` doubles its weight on a shop shelf).

Targets are written in parens after an effect value: (self) / (enemy) /
(all_enemies) / (random_enemies count=2). Bare prose in parens (explanatory
notes) is ignored. See docs/archive/sheet-authoring-handoff.md (Target 2).
"""

import argparse
import json
import os as _os_names, sys as _sys_names
_sys_names.path.insert(0, _os_names.path.dirname(_os_names.path.abspath(__file__)))
import _names  # noqa: E402
import os
import re
import sys

import openpyxl

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.dirname(SCRIPT_DIR)
XLSX_PATH = os.environ.get(
    "ITEMS_XLSX", os.path.join(PROJECT_ROOT, "tools", "Roguelikes.xlsx"))
# Output / art paths and the source sheet are module-level, so a variant importer
# could repoint them before calling `main`.
SHEET_NAME = "items"
OUT_DIR = os.path.join(PROJECT_ROOT, "data", "items2.0")
ITEM_IMG_DIR = os.path.join(PROJECT_ROOT, "images2.0", "items")
IMG_RES_PREFIX = "res://images2.0/items/"

# ItemData.ItemKind enum order. "status" is the items2.0 sheet's word for an
# item whose whole job is to hand the player a status (Vajra, Oddly Smooth
# Stone); it maps to PICKUP because those grant ONCE and keep — a PASSIVE would
# unwind the status if the item ever left the inventory.
KIND = {"passive": 0, "triggered": 1, "incremental": 1, "usable": 2,
        "weapon": 3, "scaling": 4, "pickup": 5, "status": 5, "charged": 6}
# ItemData.Rarity enum order.
# Mirrors ItemData.Rarity, which is four rungs with no holes. "epic" maps onto
# Legendary rather than being dropped on the floor: nothing in either sheet is
# rated Epic today, and if a row ever is, landing at the top of the ladder is a
# far better failure than silently defaulting to Common.
RARITY = {"common": 0, "uncommon": 1, "rare": 2, "epic": 3, "legendary": 3}
# Ratings that are NOT a rung on that ladder: they name where an item comes from,
# and every one of them means "never rolled at random" (ItemData's three class
# flags). Each maps to the ItemData bool it sets. They keep rarity 0, which is
# never read for them — ItemData.item_class() answers ahead of it.
ITEM_CLASSES = {"starter": "starter", "boss": "boss", "event": "event"}

# Trigger prefixes that map onto a TriggerBus signal. combat_start/combat_end
# are accepted as aliases for the -ed forms the engine emits.
TRIGGER_SIGNALS = {
    "combat_start": "combat_started", "combat_started": "combat_started",
    "combat_end": "combat_ended", "combat_ended": "combat_ended",
    "enemy_spawned": "enemy_spawned", "enemy_killed": "enemy_killed",
    "item_acquired": "item_acquired", "item_used": "item_used",
    "turn_tick": "turn_tick", "turn_started": "turn_started",
    "turn_ended": "turn_ended", "attack_landed": "attack_landed",
    "attack_missed": "attack_missed", "damage_taken": "damage_taken",
    "curse_removed": "curse_removed", "curse_card_removed": "curse_card_removed",
    "curse_applied": "curse_applied", "card_played": "card_played",
    "potion_used": "potion_used",
    # Games-first redesign (2.0): "after beating a game" — the dominant 2.0 item
    # trigger. The signal already exists on TriggerBus and is emitted by the
    # Overworld; harmless for legacy items (none use it).
    "game_beaten": "game_beaten",
    # "when a game is selected" — the shield economy's hook (§3): selecting a game
    # grants the tries at it, and Anchor's +1 Shield rides in on this.
    "game_selected": "game_selected",
    # "when a Bomb is spent" (§4) — fired once per bomb by GameLoop2.bomb, run-
    # scope and scene-less, whatever the blast touched (Blood Bombs' +1 Health).
    "bomb_used": "bomb_used",
    # "when the player's Health went down" — ANY source, anywhere in the run: an
    # enemy swing that got past the Shields, the Health a failed try costs, an
    # event's bill. Distinct from `damage_taken`, which is the swing: Shields
    # absorb first, so a hit can be damage taken and cost no Health at all.
    # Piggy Bank pays on the Health (§8.1).
    "health_lost": "health_lost",
    # "when the player logs a lost run at the game in play" (§3) — the tracker
    # tick, fired once per press of the button by GameLoop2.log_attempt. Ripple
    # Basin's shield rides in on this, gated to a game where nothing has been
    # ticked off yet (`if_goals=0`).
    "run_lost": "run_lost",
    # "whenever you obtain any amount of gold" — the mirror of health_lost, fired
    # once per payout by GameState.change_gold on what the purse actually took, and
    # never on a spend or on the run's opening gold (Dragon Fruit, §8.1).
    "gold_gained": "gold_gained",
    # "whenever you obtain a Card" — a card of the LOOT kind entering the pack,
    # fired once per card by GameState._note_loot_gained (Lucky Fysh, §8.1). The
    # pickup twin of card_used; nothing to do with the retired combat deck's
    # card_played.
    "card_obtained": "card_obtained",
    # "whenever you use a Card" — a card of the LOOT kind played, copies included,
    # fired once per card by CardSystem.notify_used (After Image).
    "card_used": "card_used",
    # The loot-passive hooks (docs/loot-passives.md §3). Each is a moment the
    # trinkets and passive cards named that the run had not:
    #   game_won      — a game actually BEATEN (not escaped, not lost). Narrower
    #                   than game_beaten, which is every game seen through.
    #   shop_entered  — a shop's shelf opened where the player is standing.
    #   boss_spawned  — a boss walked onto the board (any source).
    #   loot_used     — a piece of pack loot was spent (wands excepted).
    #   card_binned   — a card of the loot kind was dragged into the bin.
    "game_won": "game_won",
    "shop_entered": "shop_entered",
    "boss_spawned": "boss_spawned",
    "loot_used": "loot_used",
    "card_binned": "card_binned",
    # A weapon stunned one enemy (docs/loot-passives.md §12) — fired ONCE PER BODY
    # a swing stuns, with the swinging weapon's slot, so King Bomber's
    # `weapon_stunned if_self:` pays per enemy and only for its own swings.
    "weapon_stunned": "weapon_stunned",
    # A weapon's swing COVERED one enemy (§12) — fired once per body per strike,
    # stunned or not, with the swinging weapon's slot. Bloody Tear's
    # `weapon_hit if_self: gain_hp 1`.
    "weapon_hit": "weapon_hit",
    # A body YOUR WEAPON OR ATTACK CARD stunned (Envenom, 22 Nov 2026) — once per
    # body, with ctx.target that body, so `apply_status … target=enemy` lands on it.
    "enemy_stunned": "enemy_stunned",
    # The start of every enemy turn, once its ground has fired (Noxious Fumes).
    "enemy_turn_started": "enemy_turn_started",
    # A charge LANDED on a weapon in the pack (§12), from anything that charges
    # one — its goal, a penny, a Hairpin. Fired once per charging, whatever its
    # size, with the weapon's slot (Dumb Bell, Well-Done Steak).
    "weapon_charged": "weapon_charged",
    # A game PERFECTED: won with no lost run logged on this visit — the game
    # ranks' perfected visit (§20.1). Narrower than game_won, and fired beside it
    # (Performance Based Health Insurance).
    "game_perfected": "game_perfected",
    # The curse cards' hooks (docs/loot-passives.md §18):
    #   action_taken — a usable action was taken: a piece of pack loot used or a
    #                  relic active fired (GameState.note_action). Pain.
    #   game_ending  — the game is ending, at the step a status's bill lands, so its
    #                  Temporary Shields still stand (GameLoop2.beat_game). Not on
    #                  an escape. Decay, Regret.
    "action_taken": "action_taken",
    "game_ending": "game_ending",
    # An ENEMY'S SWING REACHED YOU (Ring of Frost, the owner, 1 Dec 2026) — once
    # per swing, shields or not, with ctx.target the body that swung, so
    # `apply_status … target=enemy` lands on whoever hit you (GameLoop2's hit).
    "enemy_hit_you": "enemy_hit_you",
    # A GAME'S BOARD IS SET — its bodies have walked on (Ice Cube, 1 Dec 2026).
    # Not `game_selected`, which fires BEFORE the board for the shields' sake
    # (Overworld2._begin_game), when this game's bodies are not there yet.
    "game_started": "game_started",
}
# Triggers whose effects default to the player (self) rather than an enemy —
# every out-of-combat / on-self hook. game_beaten is scene-less run-scope, so
# its grants (gain_hp / gain_stat / …) target the player.
SELF_DEFAULT_TRIGGERS = ("combat_started", "turn_started", "turn_ended",
                         "item_acquired", "game_beaten", "game_selected",
                         "bomb_used", "health_lost", "run_lost", "potion_used",
                         "gold_gained", "card_obtained", "card_used", "game_won",
                         "shop_entered", "boss_spawned", "loot_used",
                         "card_binned", "weapon_hit", "weapon_charged",
                         "game_perfected", "action_taken", "game_ending")
# Hooks that fire frequently enough to suppress the generic trigger log line.
# `health_lost` is on the list because in the 2.0 loop it fires on every enemy
# swing that lands AND on every failed try — a report can be a dozen of them, and
# "(Piggy Bank triggers)" a dozen times would bury the report itself. The gold
# counter moving is the feedback.
ALWAYS_SILENT = {"attack_landed", "attack_missed", "turn_tick", "damage_taken",
                 "health_lost"}

# Tokens in a "+N <token>" payload that are first-class effect types rather than
# statuses. (In a passive: clause everything is a stat bonus instead.)
HEAL_TOKENS = {"hp"}
BLOCK_TOKENS = {"block"}

# Core stats targetable by gain_stat / temp_stat etc. — informational only; the
# parser does not gate on it.
TARGET_WORDS = {"self", "enemy", "all_enemies", "random_enemies", "same"}


# --------------------------------------------------------------------------
# helpers
# --------------------------------------------------------------------------

def slugify(name: str) -> str:
    # A name two games share carries its game (tools/_names.py); the id does not.
    name = _names.strip_game(name)
    s = name.strip().lower().replace("'", "")
    s = re.sub(r"[^a-z0-9]+", "_", s)
    return s.strip("_")


def display_of(name: str) -> str:
    return re.sub(r"\s*\([^)]*\)\s*$", "", name).strip() or name


def split_top(s: str, sep: str) -> list:
    """Split on `sep` at bracket depth 0 (respecting () [] {})."""
    out, buf, depth = [], [], 0
    for ch in s:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth = max(0, depth - 1)
        if ch == sep and depth == 0:
            out.append("".join(buf))
            buf = []
        else:
            buf.append(ch)
    if buf:
        out.append("".join(buf))
    return [p.strip() for p in out if p.strip()]


def strip_notes(s: str):
    """Pull a trailing/inline target spec out of a payload token and drop any
    purely-prose parenthetical. Returns (clean_text, target, params)."""
    target = None
    params = {}
    # Find every (...) group; keep target groups, discard prose.
    def repl(m):
        nonlocal target, params
        inner = m.group(1).strip()
        toks = inner.split()
        if toks and toks[0].lower() in TARGET_WORDS:
            target = toks[0].lower()
            if target == "same":
                target = "same_target"
            for t in toks[1:]:
                if "=" in t:
                    k, v = t.split("=", 1)
                    params[k.strip()] = v.strip()
            return " "
        # not a target -> prose note, drop it
        return " "
    clean = re.sub(r"\(([^()]*)\)", repl, s)
    return re.sub(r"\s+", " ", clean).strip(), target, params


def _int(tok, default=0):
    try:
        return int(float(tok))
    except (ValueError, TypeError):
        return default


def _rating(row) -> str:
    return str(row.get("Rating", "") or "").strip().lower()


def _kind_of(name, type_str):
    # A Type word KIND has never heard of used to fall through to PASSIVE in
    # silence, which is how a re-uploaded sheet turns a Pickup into a passive
    # nobody notices until the item is removed and its grant unwinds. Say so.
    words = [w.strip().lower() for w in str(type_str or "").split(",")]
    # "Passive, Charged, 3" (Smelter) is a charged active that ALSO does something
    # while held. Charged decides how it is used, so it decides the kind.
    if "charged" in words:
        return KIND["charged"]
    word = words[0]
    if word not in KIND:
        print("  ! %s: unknown Type %r — defaulting to PASSIVE. Add it to KIND "
              "if it should be something else." % (name, str(type_str or "").strip()))
        return 0
    return KIND[word]


def _usable_uses(type_str, kind):
    # Uses-before-destroyed for a USABLE item, read from the Type cell's optional
    # count ("Usable, 3" -> 3). Bare "Usable" defaults to 1; non-usable items are
    # infinite (-1). Mirrors how "Charged, N" carries its charge cost.
    #
    # `Usable, 0` is the IV Bag's case: a usable that is never used up. It maps to
    # the same -1 a non-usable carries, because GameState.consume_item_use already
    # reads -1 as "no counter to spend" — so unlimited is not a third mode, it is
    # the absence of the counter, and 0 is how the sheet asks for it.
    if kind != KIND["usable"]:
        return -1
    parts = [p.strip() for p in str(type_str or "").split(",")]
    if len(parts) > 1 and parts[1].isdigit():
        count = int(parts[1])
        return -1 if count == 0 else count
    return 1


def _charge_cost(type_str, kind):
    # Charge cost for a CHARGED item, read from the Type cell's optional count
    # ("Charged, 2" -> 2), mirroring _usable_uses. Bare "Charged" -> 0. An
    # explicit `charged: charge_cost N` Effect clause overrides this later.
    if kind != KIND["charged"]:
        return 0
    parts = [p.strip() for p in str(type_str or "").split(",")]
    at = [p.lower() for p in parts].index("charged") if "charged" in [p.lower() for p in parts] else 0
    if len(parts) > at + 1 and parts[at + 1].isdigit():
        return max(0, int(parts[at + 1]))
    return 0


def _kv(tokens):
    """Split tokens into positional list and key=value dict."""
    pos, kv = [], {}
    for t in tokens:
        if "=" in t and not t.startswith("="):
            k, v = t.split("=", 1)
            kv[k.strip()] = v.strip()
        else:
            pos.append(t)
    return pos, kv


# --------------------------------------------------------------------------
# effect-payload parsing
# --------------------------------------------------------------------------

def _upgrade_loot(args, default_mode, raw):
    """`upgrade_loot` in either grammar -> {type, value, mode, lasts}. Shared with
    the reward DSL (generate_status_tres.py), so an event and a relic that upgrade
    write the same effect."""
    value, mode, lasts, of = 1, default_mode, "run", ""
    for tok in args:
        low = tok.lower()
        if re.fullmatch(r"\d+", low):
            value = int(low)
        elif low in ("random", "pick"):
            mode = low
        elif low in ("game", "run"):
            lasts = low
        # WHICH loot (LootUpgrade.upgradeable_of): `attack` — attack cards and
        # weapons (Whetstone) — or `skill`, the skill cards (War Paint). Left out,
        # anything that can be upgraded.
        elif low in ("attack", "skill"):
            of = low
        else:
            raise ValueError("upgrade_loot: unknown word %r in %r (want a count, "
                             "random|pick, game|run, attack|skill)" % (tok, raw))
    if value < 1:
        raise ValueError("upgrade_loot: count must be 1 or more in %r" % raw)
    out = {"type": "upgrade_loot", "value": value, "mode": mode, "lasts": lasts}
    if of:
        out["of"] = of
    return out


def parse_one_effect(raw, default_target="enemy", in_grant=False):
    """Parse a single payload effect (already comma-split) -> dict or None.
    Returns ('boost', {...}) when the effect should land in a card_grant's
    `boost` array instead of `effects`. Wrapper verbs (chance/counter/if_hp)
    are matched on the RAW text first so a trailing target like `(self)` stays
    attached to the inner effect rather than the wrapper."""
    raw = (raw or "").strip()
    if not raw:
        return None

    # N% chance [=>] <inner>
    m = re.match(r"^(\d+)%\s*chance\s*(?:=>)?\s*(.+)$", raw, re.I)
    if m:
        inner = parse_one_effect(m.group(2), default_target)
        eff = {"type": "chance", "percent": int(m.group(1))}
        if isinstance(inner, dict):
            eff["effect"] = inner
        return eff

    # one_of <effect> | <effect> | ... — ONE of the listed effects, picked at
    # random each time it fires (The Book of Sin: Gold, Health, a Bomb, a Key or a
    # piece of Loot). Each option is parsed as a payload effect of its own.
    m = re.match(r"^one_of\s+(.+)$", raw, re.I)
    if m:
        options = [parse_one_effect(p, default_target) for p in m.group(1).split("|")]
        options = [o for o in options if isinstance(o, dict)]
        if len(options) < 2:
            raise ValueError("item DSL: one_of wants two or more `|`-separated effects in %r" % raw)
        return {"type": "one_of", "effects": options}

    # counter key=K every=N -> <inner>
    m = re.match(r"^counter\s+(.+?)\s*->\s*(.+)$", raw, re.I)
    if m:
        _, kv = _kv(m.group(1).split())
        inner = parse_one_effect(m.group(2), default_target)
        eff = {"type": "counter", "key": kv.get("key", ""),
               "every": _int(kv.get("every", 0))}
        eff["effects"] = [inner] if isinstance(inner, dict) else []
        return eff

    # if_hp above/below F -> <inner>
    m = re.match(r"^if_hp\s+(above|below)\s+([0-9.]+)\s*->\s*(.+)$", raw, re.I)
    if m:
        inner = parse_one_effect(m.group(3), "self")
        eff = {"type": "if_hp", m.group(1).lower(): float(m.group(2))}
        if isinstance(inner, dict):
            eff["effect"] = inner
        return eff

    # +Replay N -> a card-grant addon keyword (matched before strip_notes eats
    # the explanatory paren).
    m = re.match(r"^\+?replay\s+(\d+)\b", raw, re.I)
    if m:
        n = int(m.group(1))
        return ("addon", "replay" if n == 1 else "replay:%d" % n)

    text, target, params = strip_notes(raw)
    if not text:
        return None
    non_lethal = "non_lethal" in raw.lower()
    toks = text.split()
    verb = toks[0].lower()

    # dmg [N|all_enemies] [value_from=..] [xN] [type=..]
    if verb == "dmg":
        rest, kv = _kv(toks[1:])
        eff = {"type": "dmg"}
        val = None
        for t in rest:
            tl = t.lower()
            if tl in TARGET_WORDS:
                target = "all_enemies" if tl == "all_enemies" else tl
            elif re.match(r"^x\d+$", tl):
                eff["value_mult"] = int(tl[1:])
            elif re.match(r"^-?\d+$", t):
                val = int(t)
        if "value_from" in kv:
            eff["value_from"] = kv["value_from"]
        if "value_mult" in kv:
            eff["value_mult"] = _int(kv["value_mult"])
        if "type" in kv:
            eff["damage_type"] = kv["type"]
        if val is not None:
            eff["value"] = val
        if in_grant:
            return ("boost", {"type": "dmg", "field": "value",
                              "amount": eff.get("value", 0)})
        eff["target"] = target or "all_enemies" if "value_from" in eff else (target or default_target)
        return eff

    # simple scalar verbs: verb N
    # `gain_empty_max_hp` is the cap without the Health to fill it — the half of
    # the Max Health split an item opts INTO. It has to be listed here or the
    # bare-verb fallthrough at the bottom swallows its amount and emits a silent
    # `{"type": "gain_empty_max_hp"}` worth nothing.
    # `gain_pill` / `gain_scroll` / `gain_potion` / `gain_loot` are the loot
    # grants (§4.3): a named kind, or the kind-blind one that rolls a three-way
    # split between them (docs/potions-design.md §8). Listed here for the same
    # reason gain_empty_max_hp is — the bare-verb fallthrough would swallow the
    # count and emit a grant of nothing.
    #
    # NOTHING AUTHORS `gain_potion` YET and that is the point of listing it: the
    # handler has been registered on EffectSystem since potions shipped, and a
    # verb the runtime answers but the generator cannot parse is a verb the sheet
    # can write and silently get nothing from — which is the exact failure
    # `rarity` sat in for two kinds before §10 caught it.
    #
    # `drop_loot` is `gain_loot`'s other half: N pieces rolled onto the
    # BATTLEFIELD FLOOR instead of into the pack (Fanny Pack), which the player
    # has to walk to before the report sweeps the board. Same reason for listing
    # it — the bare-verb fallthrough would eat the count.
    # `gain_card` is the named-kind grant for cards (Deck of Cards), and `bump` adds
    # to the counter on the piece of loot doing the firing (Rocket's payout,
    # docs/loot-passives.md §4) — both scalar for the same reason as the rest.
    # `gain_random_buff` / `remove_random_debuff` are Potion Belt's two payouts
    # (docs/loot-passives.md §6): N random Buff-kind statuses and N random carried
    # Debuffs, ONE STACK EACH. `gain_top_buff` is Cupcake's: N stacks of the Buff
    # the player carries the most of.
    SCALAR = {"draw", "gain_energy", "gain_gold", "gain_max_hp",
              "gain_empty_max_hp", "gain_hp",
              "gain_chest", "lose_hp", "heal", "block",
              "gain_pill", "gain_scroll", "gain_potion", "gain_loot",
              "drop_loot", "gain_card", "bump",
              "gain_random_buff", "remove_random_debuff", "gain_top_buff",
              # Debt's bill (docs/loot-passives.md §18): `game_beaten: lose_gold 2`.
              "lose_gold",
              # Decay's (§18): a HIT, which a Shield can stop — `lose_hp` cannot be.
              "take_damage"}
    if verb in SCALAR:
        rest, kv = _kv(toks[1:])
        nums = [int(x) for x in rest if re.match(r"^-?\d+$", x)]
        eff = {"type": verb, "value": nums[0] if nums else 0}
        # A gold payout can be SIZED by the run rather than fixed:
        #   per=N of=<stat>  -> value x (stat / N), rounded down (To the Moon)
        #   plus=counter     -> value + the firing piece's counter (Rocket)
        if verb == "gain_gold":
            if "per" in kv or "of" in kv:
                if "per" not in kv or "of" not in kv:
                    raise ValueError("item DSL: gain_gold wants per= and of= together in %r" % raw)
                eff["per"] = _int(kv["per"])
                eff["of"] = kv["of"]
            if "plus" in kv:
                if kv["plus"] != "counter":
                    raise ValueError("item DSL: gain_gold plus= only knows `counter` in %r" % raw)
                eff["plus_counter"] = True
        # block/heal default to the player; draw etc. only carry an explicit
        # target. A bare "enemy" target is the EffectSystem default and stays
        # implicit, matching the hand-authored .tres.
        tgt = target or ("self" if verb in ("block", "heal") else None)
        if tgt and tgt != "enemy":
            eff["target"] = tgt
        if verb == "lose_hp" and non_lethal:
            eff["non_lethal"] = True
        return eff

    if verb == "gain_stat":
        rest, kv = _kv(toks[1:])
        eff = {"type": "gain_stat", "stat": rest[0] if rest else "",
               "value": _int(rest[1]) if len(rest) > 1 else 0}
        # Sized by the run, as gain_gold's is: `per=2 of=unidentified_in_bag`
        # (Holdall) is +value for every 2 unidentified pieces in the firing bag.
        if "per" in kv or "of" in kv:
            if "per" not in kv or "of" not in kv:
                raise ValueError("item DSL: gain_stat wants per= and of= together in %r" % raw)
            eff["per"] = _int(kv["per"])
            eff["of"] = kv["of"]
        return eff

    # `break_into <item_id>` / `break_into random_item` — the piece of loot doing
    # the firing LEAVES THE PACK and becomes a relic: a named one (Bag Lunch ->
    # Lunch) or a random one (Wish Bone). Isaac's breaking trinkets. Its own verb
    # rather than two effects because a `5% chance` wraps exactly one.
    if verb == "break_into":
        rest, _ = _kv(toks[1:])
        if not rest:
            raise ValueError("item DSL: break_into wants an item id or random_item in %r" % raw)
        return {"type": "break_into", "item": rest[0].lower()}

    # `remove_self` — the piece of loot doing the firing LEAVES THE PACK, and nothing
    # takes its place. Guilty's way out (docs/loot-passives.md §18): `enemy_killed
    # every=5: remove_self` is a curse that goes once five enemies have fallen. A
    # curse that removes ITSELF goes whatever its keywords say — Eternal is about
    # what OTHER things can do to it.
    if verb == "remove_self":
        return {"type": "remove_self"}

    # `forge N` — Slay the Spire 2's Forge (docs/loot-passives.md §22): +N Stun on
    # every Sovereign Blade in the pack, or a new blade of 1 + N Stun when there is
    # none (scripts/runtime/Forge.gd). Furnace's `game_won every=2: forge 1`.
    if verb == "forge":
        rest, _ = _kv(toks[1:])
        nums = [int(x) for x in rest if re.match(r"^\d+$", x)]
        if not nums or nums[0] < 1:
            raise ValueError("item DSL: forge wants an amount of 1 or more in %r" % raw)
        return {"type": "forge", "value": nums[0]}

    # `place_in_row <trinket_id>` — a NEW piece of that trinket lands in a random
    # empty cell of the row the firing piece sits in (Masonry Tools' Brick,
    # docs/loot-passives.md §21). A full row is nothing.
    if verb == "place_in_row":
        rest, _ = _kv(toks[1:])
        if len(rest) != 1:
            raise ValueError("item DSL: place_in_row wants one trinket id in %r" % raw)
        return {"type": "place_in_row", "trinket": rest[0].lower()}

    # `lose_hp_per_loot N` — Regret (docs/loot-passives.md §18): lose 1 Health for
    # every N pieces of loot in the pack AND lying on the board, rounded down.
    if verb == "lose_hp_per_loot":
        rest, _ = _kv(toks[1:])
        nums = [int(x) for x in rest if re.match(r"^\d+$", x)]
        if not nums or nums[0] < 1:
            raise ValueError("item DSL: lose_hp_per_loot wants a count of 1 or more in %r" % raw)
        return {"type": "lose_hp_per_loot", "per": nums[0]}

    # `charge_random N` / `charge_random full` — top up one random relic or wand
    # that has room (Charged Penny +1, Hairpin all the way). The same pool the pill
    # `charge` op draws from (GameState.chargeable_things).
    if verb == "charge_random":
        rest, _ = _kv(toks[1:])
        if rest and rest[0].lower() == "full":
            return {"type": "charge_random", "full": True}
        return {"type": "charge_random", "value": _int(rest[0]) if rest else 1}

    if verb == "temp_stat":
        rest, _ = _kv(toks[1:])
        stat = rest[0] if rest else ""
        val = next((_int(x) for x in rest[1:] if re.match(r"^[+-]?\d+$", x)), 0)
        return {"type": "temp_stat", "stat": stat, "value": val}

    if verb == "roll_block":
        _, kv = _kv(toks[1:])
        return {"type": "roll_block", "sides": _int(kv.get("sides", 0)),
                "target": target or "self"}

    # overworld_jump <scope> [count=N] — an overworld active (Winged Boots). When
    # used on the map it flies the player to one of `count` games matching `scope`
    # (today: same_year). Marks the item overworld_usable so it can be fired from
    # the backpack / overworld HUD; the move itself is run by the Overworld scene.
    if verb == "overworld_jump":
        rest, kv = _kv(toks[1:])
        return {"type": "overworld_jump",
                "scope": rest[0] if rest else "same_year",
                "count": _int(kv.get("count", 3))}

    if verb == "roll_gold":
        m2 = re.search(r"\[([^\]]*)\]", text)
        amounts = [int(x) for x in re.findall(r"-?\d+", m2.group(1))] if m2 else []
        return {"type": "roll_gold", "amounts": amounts}

    # Games-first redesign (2.0) inert-but-structured effects. Authored now so
    # the items2.0 Effect column is complete, but they depend on systems not yet
    # built (type-teleport / obtain-item / the item pool), so with no matching
    # EffectSystem handler they safely no-op (push_warning) until those land
    # (docs/games-first-redesign.md §8.1). Args are preserved for that day.
    if verb == "teleport_type":
        rest, _ = _kv(toks[1:])
        return {"type": "teleport_type", "game_type": rest[0].lower() if rest else ""}
    if verb == "obtain_item":
        rest, _ = _kv(toks[1:])
        return {"type": "obtain_item", "pool": rest[0].lower() if rest else "any"}
    # gain_item <item_id> — a NAMED items2.0 relic, handed straight over.
    if verb == "gain_item":
        rest, _ = _kv(toks[1:])
        return {"type": "gain_item", "item": rest[0].lower() if rest else ""}
    # upgrade_loot [N] [random|pick] [game] — UPGRADE N LOOT (LootUpgrade.gd,
    # docs/loot-passives.md §19): +1 Stun on N attacks or weapons. A relic has no
    # moment to ask which, so it is `random` here unless it says otherwise; `game`
    # is Warped Tongs' "for the rest of combat", gone when the game ends.
    if verb == "upgrade_loot":
        return _upgrade_loot(toks[1:], "random", raw)
    # gain_item_per_rarity N — Calling Bell: N items, one off each rung of the
    # ladder from the bottom (Common, Uncommon, Rare), NOT N rarity rolls.
    if verb == "gain_item_per_rarity":
        rest, _ = _kv(toks[1:])
        nums = [int(x) for x in rest if re.match(r"^\d+$", x)]
        return {"type": "gain_item_per_rarity", "count": nums[0] if nums else 3}
    # add_curse <curse_id> [for N games] — a curses2.0 curse goal from an item.
    if verb == "add_curse":
        rest, _ = _kv(toks[1:])
        words = [t for t in rest if not re.match(r"^\d+$", t) and t.lower() != "for"
                 and not t.lower().startswith("game")]
        nums = [int(t) for t in rest if re.match(r"^\d+$", t)]
        return {"type": "add_curse", "curse": words[0].lower() if words else "",
                "games": nums[0] if nums else 0}
    if verb == "random_item_choice":
        rest, _ = _kv(toks[1:])
        nums = [int(x) for x in rest if re.match(r"^\d+$", x)]
        low = [t.lower() for t in rest]
        return {"type": "random_item_choice", "count": nums[0] if nums else 3,
                "destroy_self": "destroy_self" in low}

    # apply_status <status_id> [N] [target=player|current|all|random] [games=N]
    # Statuses 2.0 (docs/games-first-redesign.md §13) — how an item reaches the
    # run's goals. Target defaults to the player, the side a pickup usually lands
    # on; `target=all` is how a location blankets the board.
    #
    # `games=N` BORROWS the stacks for N games instead of granting them for good
    # (docs/potions-design.md §5.1). The timed layer was built for potions and is
    # not theirs: an item or a location that wants to lend a buff says so with the
    # same token, and omitting it means what every apply_status written before
    # potions already meant. Emitted only when authored, so no existing .tres
    # gains a key it never had.
    if verb == "apply_status":
        rest, kv = _kv(toks[1:])
        words = [t for t in rest if not re.match(r"^-?\d+$", t)]
        nums = [int(t) for t in rest if re.match(r"^-?\d+$", t)]
        eff = {"type": "apply_status",
               "status": words[0].lower() if words else "",
               "value": nums[0] if nums else 1,
               "target": kv.get("target", "player").lower()}
        if "games" in kv:
            eff["games"] = int(kv["games"])
        return eff

    # apply_tile <tile_id> [target=tile|front|all] [cols=A-B]
    # Tile effects 2.0 (docs/games-first-redesign.md §17) — how an item reaches
    # the GROUND rather than a body. `target=tile` is the sheet asking for a cell
    # to be picked, the tile-side twin of `target=enemy`, and `cols=A-B` fences
    # what the player is allowed to pick: Red Candle reaches columns 2-3, never
    # the front (where it would be a free hit on whatever is already swinging) and
    # never the back (where nothing would walk over it before it decayed).
    if verb == "apply_tile":
        rest, kv = _kv(toks[1:])
        words = [t for t in rest if not re.match(r"^-?\d+$", t)]
        out = {"type": "apply_tile",
               "tile": words[0].lower() if words else "",
               "target": kv.get("target", "tile").lower()}
        cols = kv.get("cols", "")
        if cols:
            m = re.match(r"^(\d+)\s*(?:-\s*(\d+))?$", str(cols))
            if not m:
                raise ValueError("item DSL: apply_tile cols wants `N` or `A-B`, got %r" % cols)
            out["col_min"] = int(m.group(1))
            out["col_max"] = int(m.group(2) or m.group(1))
        return out

    # apply_unit <unit_id> [target=random_empty|tile] [cols=A-B]
    # The same reach, for a UNIT rather than a tile effect (§17). Landmines takes
    # `random_empty` — the board fills with pressure on its own rather than with
    # something the player aims — so the item is worth what the enemies' routing
    # around it is worth.
    if verb == "apply_unit":
        rest, kv = _kv(toks[1:])
        words = [t for t in rest if not re.match(r"^-?\d+$", t)]
        out = {"type": "apply_unit",
               "unit": words[0].lower() if words else "",
               "target": kv.get("target", "random_empty").lower()}
        cols = kv.get("cols", "")
        if cols:
            m = re.match(r"^(\d+)\s*(?:-\s*(\d+))?$", str(cols))
            if not m:
                raise ValueError("item DSL: apply_unit cols wants `N` or `A-B`, got %r" % cols)
            out["col_min"] = int(m.group(1))
            out["col_max"] = int(m.group(2) or m.group(1))
        return out

    if verb == "upgrade_random_cards":
        _, kv = _kv(toks[1:])
        return {"type": "upgrade_random_cards",
                "card_type": kv.get("card_type", ""),
                "count": _int(kv.get("count", 0))}

    if verb in ("free_random_hand_card", "attack_double"):
        return {"type": verb}

    # reroll_enemies — D10. Every non-boss body on the battlefield is replaced by
    # a fresh roll at its OWN difficulty and game type, keeping the slot it stood
    # in. No arguments: "all non-boss enemies" is the whole of what it does.
    if verb == "reroll_enemies":
        return {"type": "reroll_enemies"}

    # reduce_card_cost <amount> [count=N] [tag=X] [type=Y] — Empty Tome.
    # Cost reduction on N random cards matching the filter, for the combat.
    if verb == "reduce_card_cost":
        rest, kv = _kv(toks[1:])
        nums = [int(x) for x in rest if re.match(r"^-?\d+$", x)]
        if nums:
            amount = abs(nums[0])
        elif "amount" in kv:
            amount = abs(_int(kv["amount"], 1))
        else:
            amount = 1
        count = _int(kv["count"], 1) if "count" in kv else 1
        return {"type": "reduce_card_cost",
                "amount": max(1, amount),
                "count": max(1, count),
                "if_card_tag": kv.get("tag", kv.get("if_card_tag", "")),
                "if_card_type": kv.get("type", kv.get("if_card_type", ""))}

    # "reset <key>" -> clears a named streak counter (Dead Eye on a miss).
    if verb == "reset":
        rest = [t for t in toks[1:] if re.match(r"^[a-z_]+$", t)]
        return {"type": "streak_reset", "key": rest[0]} if rest else None

    # "+N <token>" or "-N <token>" — status / heal / block / add_max_hp / stat
    m = re.match(r"^([+-]?[\dX]+)\s+([a-z_]+)(?:\s+(.*))?$", text, re.I)
    if m:
        amount_raw, token, tail = m.group(1), m.group(2).lower(), (m.group(3) or "")
        tail_toks = tail.split()
        _, tail_kv = _kv(tail_toks)
        is_x = amount_raw.upper().strip("+-") == "X"
        amount = _int(amount_raw)
        # streak: "+1 dead_eye streak" -> handled in parse_payload
        if "streak" in tail_toks or token == "streak":
            return None
        if token in HEAL_TOKENS:
            return {"type": "heal", "value": amount, "target": target or "self"}
        if token in BLOCK_TOKENS:
            return {"type": "block", "value": amount, "target": target or "self"}
        if token == "enemy_max_hp":
            return {"type": "add_max_hp", "value": amount}
        # status (optionally _temp) with stacks or stacks_from
        eff_type = "status"
        if "temp" in tail_toks:
            eff_type = "status_temp"
        eff = {"type": eff_type, "status": token}
        if is_x and "stacks_from" in tail_kv:
            eff["stacks_from"] = tail_kv["stacks_from"]
        else:
            eff["stacks"] = amount
        # Inherit the trigger's default target (combat_started -> self, etc.).
        # A bare "enemy" stays implicit (EffectSystem default); grants spell it.
        tgt = target or default_target
        if tgt != "enemy":
            eff["target"] = tgt
        elif in_grant:
            eff["target"] = "enemy"
        if "count" in params:
            eff["count"] = _int(params["count"])
        return eff

    # bare verb fallthrough
    return {"type": verb}


def parse_payload(payload, default_target="enemy", in_grant=False):
    """Parse a trigger payload into (effects[], boosts[], addons[])."""
    effects, boosts, addons = [], [], []
    parts = split_top(payload, ",")
    i = 0
    while i < len(parts):
        part = parts[i]
        low = part.lower()
        # streak pair: "+K name streak (target)" [+ a following "reset"]
        sm = re.match(r"^\+?(\d+)\s+([a-z_]+)\s+streak", low)
        if sm:
            key = sm.group(2)
            # "(same target)" == the enemy just hit (stored as target enemy).
            effects.append({"type": "streak_hit", "key": key,
                            "attack_bonus": True, "label": "",
                            "target": "enemy"})
            i += 1
            continue
        eff = parse_one_effect(part, default_target, in_grant)
        if isinstance(eff, tuple):
            if eff[0] == "boost":
                boosts.append(eff[1])
            elif eff[0] == "addon":
                addons.append(eff[1])
        elif eff is not None:
            effects.append(eff)
        i += 1
    return effects, boosts, addons


# --------------------------------------------------------------------------
# clause parsing -> ItemData field accumulation
# --------------------------------------------------------------------------

def parse_passive(payload):
    bonuses = {}
    for part in split_top(payload, ","):
        part, _, _ = strip_notes(part)
        # Stat names are matched case-insensitively and stored lowercase so a
        # sheet entry like "-2 Strength" still lands on the `strength` field.
        # A decimal is kept as one: Book of Revelations' +17.5 deal_chance (the
        # Devil Deal chance, scripts/runtime/DealRooms.gd) is Isaac's own number.
        m = re.match(r"^([+-]?\d+(?:\.\d+)?)\s+([a-zA-Z_]+)$", part)
        if m:
            num = m.group(1)
            bonuses[m.group(2).lower()] = float(num) if "." in num else int(num)
    return bonuses


def parse_multipliers(payload):
    """Parse "strength 1.5, dexterity 2" -> {"strength": 1.5, "dexterity": 2.0}.
    Cricket's Head: stat_multiply: strength 1.5. Each owned copy multiplies the
    named stat's effective value; copies stack multiplicatively (see GameState)."""
    out = {}
    for part in split_top(payload, ","):
        part, _, _ = strip_notes(part)
        m = re.match(r"^([a-zA-Z_]+)\s+([0-9]*\.?[0-9]+)$", part.strip())
        if m:
            out[m.group(1).lower()] = float(m.group(2))
    return out


def parse_scaling(payload):
    # "+1 strength per 20 max_hp" (Beefy Ring), or the prose form
    # "+2 max_hp per weapon card in deck (of: deck_tag:weapon)" (Jelly) where the
    # parenthetical names the machine counter and a bare "per" means per-1.
    of_note = None
    m_note = re.search(r"\(\s*of:\s*([^)\s]+)\s*\)", payload)
    if m_note:
        of_note = m_note.group(1)
        payload = payload[:m_note.start()] + payload[m_note.end():]
    m = re.match(r"^\+?(\d+)\s+([a-z_]+)\s+per\s+(?:(\d+)\s+)?([a-z_:]+)",
                 payload.strip())
    if m:
        return [{"stat": m.group(2), "value": int(m.group(1)),
                 "per": int(m.group(3)) if m.group(3) else 1,
                 "of": of_note if of_note else m.group(4)}]
    return []


def parse_verify_effects(rhs):
    """Parse the '=> ...' side of a verify clause into verification_effects."""
    rhs = rhs.strip()
    # "+1/+2 Bleed and Poison" (Rusty Razor) -> bump the STACKS of the card's
    # first TWO effects. The status names are documentation — the bumps are
    # positional (effect#0 and effect#1), like every other verify form.
    m = re.match(r"^([+-]?\d+)\s*/\s*([+-]?\d+)\s+(\w+)\s+and\s+(\w+)$", rhs)
    if m:
        inc = [int(m.group(1)), int(m.group(2))]
        return [{"type": "bump_card_effect", "effect_index": i,
                 "field": "stacks", "increments": inc} for i in (0, 1)]
    # "+1/+2 Blind" -> bump_card_effect stacks increments [1,2].
    # A damage word ("1/2 dmg" — Dexecutioner, Lil' Bomber, Lower Case r)
    # bumps `value` instead: dmg effects carry no stacks, so the old
    # stacks-always parse made those verifications silent no-ops.
    m = re.match(r"^([+-]?\d+)\s*/\s*([+-]?\d+)\s+(\w+)$", rhs)
    if m:
        field = "value" if m.group(3).lower() in ("dmg", "damage") else "stacks"
        return [{"type": "bump_card_effect", "effect_index": 0,
                 "field": field, "increments": [int(m.group(1)), int(m.group(2))]}]
    # "1/2 random fish" -> bump value
    m = re.match(r"^(\d+)\s*/\s*(\d+)\s+", rhs)
    if m:
        return [{"type": "bump_card_effect", "effect_index": 0,
                 "field": "value", "increments": [int(m.group(1)), int(m.group(2))]}]
    # "gain_gold 10/20"
    m = re.match(r"^gain_gold\s+(\d+)\s*/\s*(\d+)$", rhs)
    if m:
        return [{"type": "gain_gold", "increments": [int(m.group(1)), int(m.group(2))]}]
    # "bump effect#0.infuse +1/+2"
    m = re.match(r"^bump\s+effect#(\d+)\.(\w+)\s+([+-]?\d+)\s*/\s*([+-]?\d+)$", rhs)
    if m:
        return [{"type": "bump_card_effect", "effect_index": int(m.group(1)),
                 "field": m.group(2), "increments": [int(m.group(3)), int(m.group(4))]}]
    return []


def parse_item(row):
    name = str(row["Name"]).strip()
    iid = slugify(name)
    fields = {
        "id": iid,
        # A trailing note in parentheses is dropped — but not a GAME, which is
        # part of the name when two games share it (tools/_names.py).
        "display_name": name if _names.game_of(name) else display_of(name),
        "kind": _kind_of(name, row.get("Type", "")),
        "rarity": RARITY.get(_rating(row), 0),
        "description": str(row.get("Description") or "").strip(),
        "triggers": [],
        "card_grants": [],
        "stat_bonuses": {},
        "stat_multipliers": {},
        "scaling": [],
    }
    rating = _rating(row)
    if rating in ITEM_CLASSES:
        fields[ITEM_CLASSES[rating]] = True
    elif rating and rating not in RARITY:
        # A Rating nobody has heard of used to become a silent Common — which is
        # a Boss relic quietly joining the drop table. Say so.
        print("  ! %s: unknown Rating %r — defaulting to Common. Add it to RARITY "
              "or ITEM_CLASSES." % (name, rating))
    # USABLE pills are spent on use. The count comes from the Type cell:
    # "Usable, 3" -> 3 uses before the item is destroyed; bare "Usable" -> 1.
    # Everything else is infinite-use (-1).
    fields["max_uses"] = _usable_uses(row.get("Type", ""), fields["kind"])
    # CHARGED items carry their charge cost in the Type cell ("Charged, 2"); an
    # explicit `charged:` Effect clause below overrides it.
    _cc = _charge_cost(row.get("Type", ""), fields["kind"])
    if _cc:
        fields["charge_cost"] = _cc
    raw = str(row.get("Effect") or "").strip()
    label = fields["display_name"]

    clauses = split_top(raw, ";")
    last_trigger = None  # for continuation effects
    pending_weapon = None
    for clause in clauses:
        # split prefix : payload at depth 0
        head, _, payload = _split_head(clause)
        key = head.strip()
        kl = key.lower()
        kl0 = kl.split()[0] if kl else ""

        if kl0 == "passive":
            fields["stat_bonuses"].update(parse_passive(payload))
            last_trigger = None
        elif kl0 == "passive_status":
            # The status half of a passive grant: `passive_status: speed 3`
            # (Bionic Face Plating). Held UP by the slot — GameState puts the
            # stacks on at pickup and takes them back off when the item leaves,
            # which is what separates it from `item_acquired: apply_status`
            # (The Mark), where the status is yours to keep.
            #
            # A trailing `while <stat><op><n>` holds them up only while that is
            # true (Whore of Babylon: `while hp<=2`) — GameState switches them on
            # and off as the number moves (status_condition).
            cond = re.split(r"\s+while\s+", payload.strip(), maxsplit=1, flags=re.I)
            if len(cond) == 2:
                payload = cond[0]
                cm = re.match(r"^([a-z_]+)\s*(<=|>=|==|<|>)\s*(\d+)$", cond[1].strip().lower())
                if not cm or cm.group(1) not in ("hp", "max_hp"):
                    raise ValueError("item DSL: passive_status `while` wants "
                                     "`hp<=<n>` (or max_hp, and <, >, >=, ==) in %r" % clause)
                fields["status_condition"] = {"stat": cm.group(1), "op": cm.group(2),
                                              "value": int(cm.group(3))}
            for part in split_top(payload, ","):
                mm = re.match(r"^\+?\s*(?:(\d+)\s+([a-z_]+)|([a-z_]+)\s+(\d+))$",
                              part.strip().lower())
                if not mm:
                    raise ValueError(
                        "item DSL: passive_status wants `<status> <n>` in %r" % clause)
                sid = mm.group(2) or mm.group(3)
                fields.setdefault("status_bonuses", {})[sid] = int(mm.group(1) or mm.group(4))
            last_trigger = None
        elif kl0 == "destroy_on_damage":
            # Mewgenics' fragile trinkets: an enemy attack that costs Health
            # takes the item with it. Not every Health loss — see ItemData.
            fields["destroyed_by_enemy_damage"] = True
            last_trigger = None
        elif kl0 == "stat_multiply":
            fields["stat_multipliers"].update(parse_multipliers(payload))
            last_trigger = None
        elif kl0 in TRIGGER_SIGNALS:
            on = TRIGGER_SIGNALS[kl0]
            gates = _gates(kl)
            effects, boosts, addons = parse_payload(
                payload,
                default_target="self" if on in SELF_DEFAULT_TRIGGERS else "enemy")
            _apply_labels(effects, label)
            trig = {"on": on}
            trig.update(gates)
            silent = on in ALWAYS_SILENT or _has_counter_or_streak(effects)
            if silent:
                trig["silent"] = True
            trig["effects"] = effects
            fields["triggers"].append(trig)
            last_trigger = trig
        elif kl0 == "card_grant":
            gates = _gates(kl)
            grant = {}
            if "if_card_tag" in gates:
                grant["if_card_tag"] = gates["if_card_tag"]
            if "if_card_type" in gates:
                grant["if_card_type"] = gates["if_card_type"]
            effects, boosts, addons = parse_payload(payload, default_target="enemy", in_grant=True)
            if effects:
                grant["effects"] = effects
            if boosts:
                grant["boost"] = boosts
            if addons:
                grant["addons"] = addons
            fields["card_grants"].append(grant)
            last_trigger = None
        elif kl0 == "scaling":
            fields["scaling"] = parse_scaling(payload)
            last_trigger = None
        elif kl0 == "weapon":
            fields["weapon_card_id"] = payload.strip()
            pending_weapon = True
            last_trigger = None
        elif kl0 == "verify":
            q, _, rhs = payload.partition("=>")
            fields["verification_question"] = q.strip()
            fields["verification_effects"] = parse_verify_effects(rhs)
            last_trigger = None
        elif kl0 == "perfect":
            _parse_perfect(fields, payload)
            last_trigger = None
        elif kl0 == "status_amplify":
            fields["status_amplify"] = _amp(payload)
            last_trigger = None
        elif kl0 == "status_immunity":
            # "status_immunity: weak, frail" -> PackedStringArray of status ids the
            # player can no longer gain (Ginger, Turnip).
            fields["status_immunity"] = [t.strip().lower()
                                         for t in split_top(payload, ",") if t.strip()]
            last_trigger = None
        elif kl0 == "attack_damage_bonus":
            fields["attack_damage_bonus"] = _brace_dict(payload)
            last_trigger = None
        elif kl0 == "upgrade_card_types":
            fields["upgrade_card_types"] = [payload.split()[0].strip()] if payload.split() else []
            last_trigger = None
        elif kl0 == "stat_mirror":
            fields["stat_mirror"] = _mirror(payload)
            last_trigger = None
        elif kl0 == "stat_floor":
            fields["stat_floor"] = _bracket_list(payload)
            last_trigger = None
        elif kl0 == "stat_gain_bonus":
            fields["stat_gain_bonus"] = _brace_dict(payload)
            last_trigger = None
        elif kl0 == "caps_max_hp":
            # Handcuffs: the payload is prose ("locks max_hp at its current
            # value while owned"); the runtime lives in GameState.max_hp_cap.
            fields["caps_max_hp"] = True
            last_trigger = None
        elif kl0 == "negate_lethal":
            fields["negate_lethal"] = True
            last_trigger = None
        elif kl0 == "reroll_low_rarity":
            fields["reroll_low_rarity"] = True
            last_trigger = None
        elif kl0 == "carries_leftover_energy":
            fields["carries_leftover_energy"] = True
            last_trigger = None
        elif kl0 == "pills_positive":
            # Lucky Foot: a Negative pill taken while this is held rerolls into a
            # random Positive one. Neutral pills are untouched, and the colour
            # still identifies as what it actually is (§4.3).
            fields["pills_positive"] = True
            last_trigger = None
        elif kl0 == "echo_loot":
            # Echo Chamber: using loot also uses a copy of the last N used since
            # this was picked up. A count, not a bool — the memory's depth is the
            # sheet's to set.
            fields["echo_loot"] = _int(re.search(r"\d+", clause).group(0), 3)
            last_trigger = None
        elif kl0 == "bomb_stun":
            # RETIRED (§13.2, §17). Sticky Bombs used to stun whatever a blast
            # failed to destroy, off a flag of its own and a counter of its own;
            # it lays the Web TILE now, which stuns through the Stun status like
            # every other piece of content that touches it. `ItemData.bomb_stun`
            # is gone, so a row that still asks for it would generate a .tres
            # naming a property nothing reads — refused out loud rather than
            # written and silently ignored.
            raise ValueError(
                "%s: `bomb_stun` is retired — write `bomb_tile web` instead, "
                "which is how a bomb stuns now (docs/games-first-redesign.md "
                "§13.2)" % name)
        elif kl0 == "bomb_cardinal":
            # Brimstone Bombs: the blast runs down the target's row and column.
            fields["bomb_cardinal"] = True
            last_trigger = None
        elif kl0 == "bomb_tile":
            # Hot Bombs: every cell the blast covered is left carrying a tile
            # effect (§17). Widened by Brimstone for free, because what it reads
            # is the blast rather than the target — a bomb that failed to kill
            # still costs the survivor a stack of Burn a turn for three games.
            mm = re.match(r"bomb_tile\s+([a-z_]+)", kl)
            if not mm:
                raise ValueError("item DSL: bomb_tile needs <tile> in %r" % clause)
            fields["bomb_tile"] = mm.group(1)
            last_trigger = None
        elif kl0 == "death_tile":
            # Gasoline: the square a defeated enemy fell in is left carrying a
            # tile effect (§17). The twin of bomb_tile, and deliberately NOT the
            # same flag — a bomb never reaches GameLoop2._defeat, so an item can
            # lay ground on kills without laying it on the bombs that skip them.
            mm = re.match(r"death_tile\s+([a-z_]+)", kl)
            if not mm:
                raise ValueError("item DSL: death_tile needs <tile> in %r" % clause)
            fields["death_tile"] = mm.group(1)
            last_trigger = None
        elif kl0 == "grid_grow":
            # Mine-r Construction: the battlefield gains a column and a row.
            fields["grid_grow"] = True
            last_trigger = None
        elif kl0 == "front_column_slow":
            # Censer: a body in the FRONT N columns sits out every EXTRA turn —
            # one a body gets beyond the lost runs that are the board's clock
            # (§8.2). `front_column_slow 2`; a bare word is the front column only.
            mm = re.search(r"\d+", clause)
            fields["front_column_slow"] = max(1, int(mm.group(0))) if mm else 1
            last_trigger = None
        elif kl0 == "harmless_status":
            # Gecko Gi, held: a status's missed bill deals the player NO DAMAGE
            # (docs/loot-passives.md §17). `harmless_status burn[,marked]` — the
            # status still sits on you and its row is still on the checklist;
            # only the `take_damage` half of its price is waived.
            mm = re.match(r"harmless_status\s+([a-z_,\s]+)$", kl)
            if not mm:
                raise ValueError("item DSL: harmless_status wants a status id in %r" % clause)
            fields["harmless_statuses"] = [t.strip() for t in mm.group(1).split(",")
                                           if t.strip()]
            last_trigger = None
        elif kl0 == "bank_shields":
            # Barricade, held: every game that resolves banks the Temporary
            # Shields it left standing into Shields (docs/loot-passives.md §8).
            fields["bank_shields"] = True
            last_trigger = None
        elif kl0 == "weapon_area":
            # Seeking Edge, held: one weapon's swing covers a different AREA —
            # `weapon_area sovereign_blade row` (WeaponSystem.area_of). A card's
            # rule, like gold_debt.
            mm = re.match(r"weapon_area\s+([a-z0-9_]+)\s+(\S+)$", kl)
            if not mm:
                raise ValueError("item DSL: weapon_area wants <weapon id> <area> in %r" % clause)
            fields.setdefault("weapon_area", {})[mm.group(1)] = mm.group(2)
            last_trigger = None
        elif kl0 == "gold_debt":
            # Credit Card, held: shop purchases may take Gold down to -N
            # (GameState.gold_debt_limit). Copies add up.
            mm = re.search(r"\d+", clause)
            fields["gold_debt"] = int(mm.group(0)) if mm else 20
            last_trigger = None
        elif kl0 == "echo_first_loot":
            # Echo Form, held: the FIRST piece of loot used in each game plays N
            # additional copies (docs/loot-passives.md §8).
            mm = re.search(r"\d+", clause)
            fields["echo_first_loot"] = int(mm.group(0)) if mm else 1
            last_trigger = None
        elif kl0 == "weapon_stun":
            # Whetstone / the Hero swords: WEAPONS beside this piece swing with
            # +N Stun (docs/loot-passives.md §12). `dirs=adjacent` is every side;
            # `dirs=up,down` only the cells above and below.
            mm = re.match(r"weapon_stun\s+\+?(\d+)(?:\s+dirs\s*=\s*([a-z,]+))?", kl)
            if not mm:
                raise ValueError("item DSL: weapon_stun wants `+N [dirs=..]` in %r" % clause)
            dirs = (mm.group(2) or "adjacent").split(",")
            if dirs == ["adjacent"]:
                dirs = ["up", "down", "left", "right"]
            for d in dirs:
                if d not in ("up", "down", "left", "right"):
                    raise ValueError("item DSL: weapon_stun dir %r in %r" % (d, clause))
            fields["weapon_stun"] = {"amount": int(mm.group(1)), "dirs": dirs}
            last_trigger = None
        elif kl0 == "stun_per_food":
            # Stankus' Toothpick: +N Stun on its own swing for every `per` foods
            # touching it (§12).
            mm = re.match(r"stun_per_food\s+\+?(\d+)(?:\s+per\s*=\s*(\d+))?", kl)
            if not mm:
                raise ValueError("item DSL: stun_per_food wants `+N per=M` in %r" % clause)
            fields["stun_per_food"] = {"amount": int(mm.group(1)),
                                       "per": max(1, int(mm.group(2) or 1))}
            last_trigger = None
        elif kl0 == "replay_on_use":
            # Lightning Ring / Thunder Loop: every swing leaves the weapon +N
            # Replay — one more strike on each swing after — up to `max` Replays
            # (docs/loot-passives.md §12). Counted on the pack entry, so it rides
            # an evolution.
            mm = re.match(r"replay_on_use\s+\+?(\d+)(?:\s+max\s*=\s*(\d+))?", kl)
            if not mm:
                raise ValueError("item DSL: replay_on_use wants `+N [max=M]` in %r" % clause)
            fields["replay_gain"] = {"amount": int(mm.group(1)),
                                     "max": int(mm.group(2) or 0)}
            last_trigger = None
        elif kl0 == "weapon_retrigger":
            # Duplicator: WEAPONS beside this piece fire their whole swing N extra
            # times (§12). `dirs=` as weapon_stun reads it.
            mm = re.match(r"weapon_retrigger\s+\+?(\d+)(?:\s+dirs\s*=\s*([a-z,]+))?", kl)
            if not mm:
                raise ValueError("item DSL: weapon_retrigger wants `+N [dirs=..]` in %r" % clause)
            dirs = (mm.group(2) or "adjacent").split(",")
            if dirs == ["adjacent"]:
                dirs = ["up", "down", "left", "right"]
            for d in dirs:
                if d not in ("up", "down", "left", "right"):
                    raise ValueError("item DSL: weapon_retrigger dir %r in %r" % (d, clause))
            fields["weapon_retrigger"] = {"amount": int(mm.group(1)), "dirs": dirs}
            last_trigger = None
        elif kl0 == "charge_bonus":
            # Fanny Pack (a bag): a charge landing on a piece inside it has this
            # chance to land twice (§6, §12).
            mm = re.search(r"(\d+)\s*%", clause)
            if not mm:
                raise ValueError("item DSL: charge_bonus wants `N%%` in %r" % clause)
            fields["charge_bonus_chance"] = int(mm.group(1)) / 100.0
            last_trigger = None
        elif kl0 == "copy_right":
            # Blueprint: this piece does whatever the piece in the pack slot to
            # its RIGHT does (docs/loot-passives.md §2). Positional, so it only
            # means something on loot — a relic has no neighbours.
            fields["copy_neighbour"] = "right"
            last_trigger = None
        elif kl0 == "grid_length":
            # Philosophers Stone / Runic Dome: a column and no row — distance to
            # cross without an extra lane to be attacked from.
            fields["grid_length_grow"] = True
            last_trigger = None
        elif kl0 == "hide_spawns":
            # Runic Dome: the enemy on an offered game stops being previewed.
            fields["hide_spawns"] = True
            last_trigger = None
        elif kl0 == "spawn_status":
            # Philosophers Stone: `spawn_status strength 1` — every enemy that
            # spawns while this is owned arrives already carrying the status.
            mm = re.match(r"spawn_status\s+([a-z_]+)(?:\s+(\d+))?", kl)
            if not mm:
                raise ValueError("item DSL: spawn_status needs <status> [n] in %r" % clause)
            fields.setdefault("spawn_statuses", {})[mm.group(1)] = int(mm.group(2) or 1)
            last_trigger = None
        elif kl0 == "loot_multiplier":
            # Sacred Bark: every loot consumable resolves at this multiple.
            fields["loot_multiplier"] = _int(re.search(r"\d+", clause).group(0), 1)
            last_trigger = None
        elif kl0 == "heal_multiplier":
            # Rejuvenation Rack: every heal lands at this multiple. Read at
            # GameState.change_hp, the choke point every gain funnels through.
            fields["heal_multiplier"] = _int(re.search(r"\d+", clause).group(0), 1)
            last_trigger = None
        elif kl0 == "gold_per_enemy":
            # Golden Idol: every defeated enemy pays this much extra Gold.
            fields["gold_per_enemy"] = _int(re.search(r"\d+", clause).group(0), 0)
            last_trigger = None
        elif kl0 == "shop_discount":
            # Steam Sale: every shop price cut by N percent.
            fields["shop_discount"] = _int(re.search(r"\d+", clause).group(0), 0)
            last_trigger = None
        elif kl0 == "link_loot":
            # Link Cable: every piece in the pack counts as touching every other,
            # in every direction (docs/loot-passives.md §15). Read by
            # LootPassives.linked through GameState.links_loot.
            fields["link_loot"] = True
            last_trigger = None
        elif kl0 == "loot_kind_weight":
            # Smelter: `loot_kind_weight: {trinket: 2}` multiplies a kind's weight in
            # the kind-blind loot roll (GameState.roll_loot_kind) while it is held.
            fields["loot_kind_weights"] = _brace_dict(payload)
            last_trigger = None
        elif kl0 == "duplicate_items":
            # Ultra Duplicator: every item obtained arrives with an extra copy.
            # Items only (the items sheet), never pack loot. Read by
            # GameState.add_item through GameState.item_duplicates.
            fields["duplicate_items"] = True
            last_trigger = None
        elif kl0 == "boss_chest_bonus":
            # There's Options: chest POINTS added to a BOSS's drop. One item off a
            # body is a Small chest (1 of 1); +1 point buys the next rung of the
            # size ladder, so the boss's becomes 1 of 2.
            fields["boss_chest_bonus"] = _int(re.search(r"\d+", clause).group(0), 0)
            last_trigger = None
        elif kl0 == "base_chest_bonus":
            # Mom's Key: chest POINTS added to the point a BEATEN game is worth on
            # its own, so the kill chest starts a rung up the size ladder.
            fields["base_chest_bonus"] = _int(re.search(r"\d+", clause).group(0), 0)
            last_trigger = None
        elif kl0 == "lower_hp_damage_mult":
            fields["lower_hp_damage_mult"] = float(re.search(r"[0-9.]+", payload).group(0))
            last_trigger = None
        elif kl0.startswith("gold_spend_stat_per"):
            fields["gold_spend_stat_per"] = _int(re.search(r"\d+", clause).group(0))
            last_trigger = None
        elif kl0 == "level_up":
            mm = re.search(r"(\d+)%", payload)
            fields["bonus_level_up_chance"] = (int(mm.group(1)) / 100.0) if mm else 0.0
            last_trigger = None
        elif kl0 == "charged":
            mm = re.search(r"charge_cost\s+(\d+)", clause)
            fields["charge_cost"] = int(mm.group(1)) if mm else 0
            last_trigger = None
        else:
            # continuation: a bare effect (e.g. "if_hp above 0.5 -> lose_hp 10")
            if last_trigger is not None:
                effects, _, _ = parse_payload(clause, default_target="self")
                _apply_labels(effects, label)
                last_trigger["effects"].extend(effects)

    # An item whose active effect is an OVERWORLD action (Winged Boots' jump,
    # Ride the Bus' type-teleport, Wand of Wishing's obtain-item) is usable on
    # the map, so mark it: the runtime enables its overworld-HUD use button and
    # routes the effect into the mounted Overworld scene (docs/games-first-
    # redesign.md §8).
    _OVERWORLD_EFFECTS = ("overworld_jump", "teleport_type", "obtain_item")
    for trig in fields["triggers"]:
        for eff in trig.get("effects", []):
            if isinstance(eff, dict) and eff.get("type") in _OVERWORLD_EFFECTS:
                fields["overworld_usable"] = True

    return fields


# THE PASSIVE A PIECE OF LOOT CARRIES (docs/loot-passives.md) — a trinket's Effect
# cell, or a passive card's — compiled with the relic grammar above and cut down to
# the fields the loot runner (`LootPassives`) actually hands to the relic machinery.
#
# Anything else the grammar can produce is REFUSED rather than dropped. Most relic
# flags (heal_multiplier, front_column_slow, …) are read straight off the relic
# shelf, so a trinket authoring one would print a promise the runtime never reads —
# the exact silent failure every generator here exists to turn into a loud one.
LOOT_PASSIVE_FIELDS = ("triggers", "stat_bonuses", "status_bonuses", "copy_neighbour",
                       "bank_shields", "echo_first_loot", "gold_debt", "weapon_stun",
                       "stun_per_food", "charge_bonus_chance", "replay_gain",
                       "weapon_retrigger", "harmless_statuses", "weapon_area")
# Everything parse_item always emits whatever the Effect said, so never a refusal.
_ROW_FIELDS = ("id", "display_name", "kind", "rarity", "description", "max_uses",
               "card_grants", "stat_multipliers", "scaling")


def parse_loot_passive(name, effect_text, allow_empty=False):
    f = parse_item({"Name": name, "Type": "Passive", "Effect": effect_text or ""})
    out = {k: f[k] for k in LOOT_PASSIVE_FIELDS if f.get(k)}
    extra = [k for k, v in f.items()
             if k not in LOOT_PASSIVE_FIELDS and k not in _ROW_FIELDS
             and v not in (None, [], {}, 0, False, "")]
    for k in ("card_grants", "stat_multipliers", "scaling"):
        if f.get(k):
            extra.append(k)
    if extra:
        raise ValueError("%s: a loot passive cannot author %s — only triggers, "
                         "passive:, passive_status:, copy_right, bank_shields, "
                         "echo_first_loot, gold_debt, weapon_stun, stun_per_food, "
                         "replay_on_use, weapon_retrigger, harmless_status, weapon_area "
                         "and charge_bonus "
                         "reach the pack "
                         "(docs/loot-passives.md §3)" % (name, ", ".join(sorted(extra))))
    if not out and not allow_empty:
        raise ValueError("%s: its Effect %r compiles to nothing" % (name, effect_text))
    return {"triggers": out.get("triggers", []),
            "stat_bonuses": out.get("stat_bonuses", {}),
            "status_bonuses": out.get("status_bonuses", {}),
            "copy_neighbour": out.get("copy_neighbour", ""),
            "bank_shields": bool(out.get("bank_shields", False)),
            "echo_first_loot": int(out.get("echo_first_loot", 0)),
            "gold_debt": int(out.get("gold_debt", 0)),
            "weapon_stun": out.get("weapon_stun", {}),
            "stun_per_food": out.get("stun_per_food", {}),
            "charge_bonus_chance": float(out.get("charge_bonus_chance", 0.0)),
            "replay_gain": out.get("replay_gain", {}),
            "weapon_retrigger": out.get("weapon_retrigger", {}),
            "harmless_statuses": out.get("harmless_statuses", []),
            "weapon_area": out.get("weapon_area", {})}


def _split_head(clause):
    """Split a clause into (head, ':', payload) at depth-0 first colon, but not
    on a '://' or inside brackets. The head is the trigger prefix + gates."""
    depth = 0
    for i, ch in enumerate(clause):
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth = max(0, depth - 1)
        elif ch == ":" and depth == 0:
            return clause[:i], ":", clause[i + 1:]
    return clause, "", ""


def _gates(head_lower):
    g = {}
    for m in re.finditer(r"if_turn\s*=\s*(\d+)", head_lower):
        g["if_turn"] = int(m.group(1))
    for m in re.finditer(r"if_type\s*=\s*([a-z_]+)", head_lower):
        g["if_card_type"] = m.group(1)
    for m in re.finditer(r"if_tag\s*=\s*([a-z_]+)", head_lower):
        g["if_card_tag"] = m.group(1)
    # "only when this many goals have been ticked off at the game in play" —
    # Ripple Basin's `if_goals=0`. Read against the count the firing hook puts in
    # its context (`goals_met`); a hook that carries no such count never matches,
    # which is what a gate about goals should do outside a game.
    for m in re.finditer(r"if_goals\s*=\s*(\d+)", head_lower):
        g["if_goals_met"] = int(m.group(1))
    # "only when the body was a BOSS" — Rocket's `enemy_killed if_boss:`. Read
    # against the `boss` flag the hook puts in its context; a hook that carries no
    # such flag refuses, like every gate.
    if re.search(r"\bif_boss\b", head_lower):
        g["if_boss"] = True
    # "at most once per game played" — Trading Card. The runtime remembers, on the
    # piece doing the firing, which game it last paid out at.
    if re.search(r"\bonce_per_game\b", head_lower):
        g["once_per_game"] = True
    # "only when the piece of loot the hook is about is of this kind" — Potion
    # Belt's `loot_used if_loot=potion`. Read against `entry.type` in the hook's
    # context; a hook that names no piece refuses.
    for m in re.finditer(r"if_loot\s*=\s*([a-z_]+)", head_lower):
        g["if_loot_type"] = m.group(1)
    # "only when that piece was spent from a cell of THIS bag" — Potion Belt again
    # (docs/loot-passives.md §6). Means something only on a bag's own trigger; on
    # anything else it refuses, because nothing else has cells to be inside.
    if re.search(r"\bif_in_bag\b", head_lower):
        g["if_in_bag"] = True
    # "on every Nth firing" — Potion Belt's every fourth potion. The count is kept
    # on the piece doing the firing, like `once_per_game`'s claim, so it rides the
    # save and a second belt counts its own.
    for m in re.finditer(r"\bevery\s*=\s*(\d+)", head_lower):
        g["every"] = int(m.group(1))
    # "each firing is +1 CHARGE, and it pays at N" — the foods (docs/loot-passives.md
    # §11). The same count `every` keeps, and it IS the piece's charges: that is
    # what lets anything that charges loot (Charged Penny, Hairpin, 48 Hour Energy,
    # a Fanny Pack) push a food along as well as a defeated enemy can.
    for m in re.finditer(r"\bcharges\s*=\s*(\d+)", head_lower):
        g["every"] = int(m.group(1))
        g["charges"] = True
    # "only when the hook is about THIS piece" — King Bomber's `weapon_stunned
    # if_self:`. Read against the `slot` the hook carries, as `if_in_bag` is.
    if re.search(r"\bif_self\b", head_lower):
        g["if_self"] = True
    # "only when a Shield is still standing as the game ends" — Knight Cap's
    # `game_beaten if_shields:`. Read against `shields_left`, which the report puts
    # in game_beaten's context (Temporary Shields the swings left, plus Shields);
    # a hook that carries no count refuses.
    if re.search(r"\bif_shields\b", head_lower):
        g["if_shields"] = True
    return g


def _has_counter_or_streak(effects):
    for e in effects:
        if e.get("type") in ("counter", "streak_hit", "streak_reset"):
            return True
    return False


def _apply_labels(effects, label):
    for e in effects:
        if e.get("type") in ("counter", "streak_hit"):
            e["label"] = label
            _apply_labels(e.get("effects", []), label)


def _parse_perfect(fields, payload):
    p = payload.strip()
    m = re.search(r"(\d+)%\s*to\s*treat", p, re.I)
    if "verify" in p.lower() and m:
        fields["perfect_save_chance"] = int(m.group(1)) / 100.0
        fields["perfect_aware"] = True
        return
    eff = parse_one_effect(p, "self")
    if isinstance(eff, dict):
        fields["perfect_effects"] = [eff]
        fields["perfect_aware"] = True


def _amp(payload):
    out = {}
    for part in split_top(payload, ","):
        part, _, _ = strip_notes(part)
        m = re.match(r"^([+-]?\d+)\s+([a-z_]+)$", part)
        if m:
            out[m.group(2)] = int(m.group(1))
    return out


def _brace_dict(payload):
    m = re.search(r"\{([^}]*)\}", payload)
    inner = m.group(1) if m else payload
    out = {}
    for part in inner.split(","):
        if ":" in part:
            k, v = part.split(":", 1)
            out[k.strip()] = _int(v.strip())
    return out


def _mirror(payload):
    m = re.search(r"\{(.*)\}", payload)
    inner = m.group(1) if m else payload
    km = re.match(r"\s*([a-z_]+)\s*:\s*\[([^\]]*)\]", inner)
    if km:
        return {km.group(1): [x.strip() for x in km.group(2).split(",") if x.strip()]}
    return {}


def _bracket_list(payload):
    m = re.search(r"\[([^\]]*)\]", payload)
    inner = m.group(1) if m else payload
    return [x.strip() for x in inner.split(",") if x.strip()]


# --------------------------------------------------------------------------
# .tres emission
# --------------------------------------------------------------------------

def gd_str(s) -> str:
    s = "" if s is None else str(s)
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").replace("\r", " ")


def packed(items) -> str:
    return "PackedStringArray(%s)" % ", ".join('"%s"' % gd_str(i) for i in items)


def gd_value(v) -> str:
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, str):
        return '"%s"' % gd_str(v)
    if isinstance(v, list):
        return "[" + ", ".join(gd_value(x) for x in v) + "]"
    if isinstance(v, dict):
        return "{" + ", ".join('"%s": %s' % (gd_str(k), gd_value(val)) for k, val in v.items()) + "}"
    raise TypeError(type(v))


def _item_image_map():
    """Lowercased stem -> actual on-disk PNG stem in ITEM_IMG_DIR, built once.
    Lets the image lookup match case-insensitively so a sheet File like
    `CharmOfTheVampire` still resolves to the real `CharmoftheVampire.png` on a
    case-sensitive filesystem (Linux CI), instead of silently dropping the art."""
    cache = _item_image_map.__dict__.setdefault("cache", None)
    if cache is None:
        cache = {}
        if os.path.isdir(ITEM_IMG_DIR):
            for fn in os.listdir(ITEM_IMG_DIR):
                if fn.lower().endswith(".png"):
                    stem = fn[:-4]
                    cache[stem.lower()] = stem
        _item_image_map.cache = cache
    return cache


def item_tres(row):
    f = parse_item(row)
    iid = f["id"]
    img_name = display_of(str(row["Name"]).strip())
    img_file = str(row.get("File") or "").strip() or img_name
    img_res = None
    img_map = _item_image_map()
    for cand in (img_file, img_name):
        stem = img_map.get(cand.lower())
        if stem is not None:
            img_res = "%s%s.png" % (IMG_RES_PREFIX, stem)
            break

    lines = []
    # The picture is named by PATH and loaded on first read (ItemData.image), not
    # an ExtResource, which Data would decode at boot (performance-backlog §8).
    load_steps = 2
    lines.append('[gd_resource type="Resource" script_class="ItemData" load_steps=%d '
                 'format=3 uid="uid://item_%s"]' % (load_steps, iid))
    lines.append("")
    lines.append('[ext_resource type="Script" '
                 'path="res://scripts/resources/ItemData.gd" id="1_item"]')
    lines.append("")
    lines.append("[resource]")
    lines.append('script = ExtResource("1_item")')
    lines.append('id = &"%s"' % iid)
    lines.append('display_name = "%s"' % gd_str(f["display_name"]))
    lines.append("kind = %d" % f["kind"])
    lines.append("rarity = %d" % f["rarity"])
    for flag in ITEM_CLASSES.values():
        if f.get(flag):
            lines.append("%s = true" % flag)
    lines.append('description = "%s"' % gd_str(f["description"]))
    lines.append("triggers = %s" % gd_value(f["triggers"]))
    if f["card_grants"]:
        lines.append("card_grants = %s" % gd_value(f["card_grants"]))
    lines.append("stat_bonuses = %s" % gd_value(f["stat_bonuses"]))
    if f.get("stat_multipliers"):
        lines.append("stat_multipliers = %s" % gd_value(f["stat_multipliers"]))
    if f["scaling"]:
        lines.append("scaling = %s" % gd_value(f["scaling"]))
    # one-off fields, emitted only when present
    for key, gd in [
        ("status_amplify", lambda v: gd_value(v)),
        ("status_immunity", lambda v: packed(v)),
        ("upgrade_card_types", lambda v: packed(v)),
        ("attack_damage_bonus", lambda v: gd_value(v)),
        ("carries_leftover_energy", lambda v: "true"),
        ("lower_hp_damage_mult", lambda v: str(v)),
        ("gold_spend_stat_per", lambda v: str(v)),
        ("stat_mirror", lambda v: gd_value(v)),
        ("stat_floor", lambda v: packed(v)),
        ("negate_lethal", lambda v: "true"),
        ("stat_gain_bonus", lambda v: gd_value(v)),
        ("caps_max_hp", lambda v: "true"),
        ("reroll_low_rarity", lambda v: "true"),
        ("overworld_usable", lambda v: "true"),
        ("charge_cost", lambda v: str(v)),
        ("weapon_card_id", lambda v: '&"%s"' % gd_str(v)),
        ("verification_question", lambda v: '"%s"' % gd_str(v)),
        ("verification_effects", lambda v: gd_value(v)),
        ("perfect_aware", lambda v: "true"),
        ("perfect_effects", lambda v: gd_value(v)),
        ("perfect_save_chance", lambda v: str(v)),
        ("bonus_level_up_chance", lambda v: str(v)),
        ("pills_positive", lambda v: "true"),
        ("echo_loot", lambda v: str(v)),
        ("bomb_stun", lambda v: "true"),
        ("bomb_cardinal", lambda v: "true"),
        ("bomb_tile", lambda v: '&"%s"' % gd_str(v)),
        ("death_tile", lambda v: '&"%s"' % gd_str(v)),
        ("grid_grow", lambda v: "true"),
        ("front_column_slow", lambda v: str(int(v))),
        ("grid_length_grow", lambda v: "true"),
        ("hide_spawns", lambda v: "true"),
        ("spawn_statuses", lambda v: gd_value(v)),
        ("loot_multiplier", lambda v: str(v)),
        ("heal_multiplier", lambda v: str(v)),
        ("gold_per_enemy", lambda v: str(v)),
        ("shop_discount", lambda v: str(v)),
        ("link_loot", lambda v: "true"),
        ("duplicate_items", lambda v: "true"),
        ("loot_kind_weights", lambda v: gd_value(v)),
        ("boss_chest_bonus", lambda v: str(v)),
        ("base_chest_bonus", lambda v: str(v)),
        ("status_bonuses", lambda v: gd_value(v)),
        ("status_condition", lambda v: gd_value(v)),
        ("destroyed_by_enemy_damage", lambda v: "true"),
    ]:
        if key in f and f[key] not in (None, [], {}, 0, False, ""):
            lines.append("%s = %s" % (key, gd(f[key])))
    if f["kind"] == KIND["charged"] or f.get("charge_cost"):
        lines.append("starts_charged = true")
    else:
        lines.append("max_uses = %d" % f["max_uses"])
    src = str(row.get("Reference") or row.get("Game") or "").strip()
    # source_game comes from the existing .tres; keep blank if unknown
    lines.append('source_game = "%s"' % gd_str(src if src.upper() not in ("", "N/A") else ""))
    tags = [t.strip() for t in str(row.get("tags") or "").split(",")
            if t.strip() and t.strip().lower() not in ("n/a", "none")]
    lines.append("tags = %s" % packed(tags))
    # `pools` is WHERE a relic is drawn from, which is a different question from
    # `tags` (what it is ABOUT — bomb, blood, dice). Only `shop` is wired up
    # today: it doubles the item's weight on a shop shelf (ShopSystem._draw_one).
    # `devil_room` / `angel_room` are authored ahead of the encounters that will
    # read them, and are inert until then.
    pools = [p.strip().lower() for p in str(row.get("pools") or "").split(",")
             if p.strip() and p.strip().lower() not in ("n/a", "none")]
    if pools:
        lines.append("pools = %s" % packed(pools))
    if img_res:
        lines.append('image_path = "%s"' % img_res)
    return iid, "\n".join(lines) + "\n"


def rows(sheet):
    headers = [str(c.value).strip() if c.value is not None else "" for c in sheet[1]]
    for r in sheet.iter_rows(min_row=2, values_only=True):
        if not r or r[0] is None:
            continue
        yield dict(zip(headers, r))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--all", action="store_true",
                    help="also emit rows that have no existing .tres yet")
    ap.add_argument("--list", action="store_true",
                    help="print parses, do not write")
    args = ap.parse_args()

    wb = openpyxl.load_workbook(XLSX_PATH, data_only=True)
    sheet = wb[SHEET_NAME]
    os.makedirs(OUT_DIR, exist_ok=True)
    existing = {f[:-5] for f in os.listdir(OUT_DIR) if f.endswith(".tres")}

    written = []
    for row in rows(sheet):
        iid = slugify(str(row["Name"]).strip())
        if not args.all and iid not in existing:
            continue
        iid2, text = item_tres(row)
        if args.list:
            print("=== %s ===\n%s" % (iid2, text))
            continue
        with open(os.path.join(OUT_DIR, iid2 + ".tres"), "w", encoding="utf-8") as fh:
            fh.write(text)
        written.append(iid2)
    if not args.list:
        print("Wrote %d item .tres to %s" % (len(written), OUT_DIR))
