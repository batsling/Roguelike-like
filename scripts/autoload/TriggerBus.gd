extends Node

# Global signal hub for item / card / event triggers.
# Items declare {on: "combat_start", effects: [...]} and the system
# connects them to the matching signal at acquisition time.
#
# The combat scene (and overworld, event modal, etc.) emit these signals
# at the appropriate moments. Most signals carry a context Dictionary so
# handlers can inspect/modify what's happening.

# --- Combat lifecycle ---
# All signals on this bus are declared here but emitted from other
# scripts (combat scene, overworld, event modal, etc.). Godot flags
# them as unused locally, hence the warning block.
@warning_ignore_start("unused_signal")
signal combat_started(ctx: Dictionary)
signal combat_ended(ctx: Dictionary)        # ctx.victory: bool

# --- Turn lifecycle ---
signal turn_started(ctx: Dictionary)        # ctx.turn: int — a discrete turn /
                                            # combat ROOM begins. Drives "on the
                                            # Nth turn" one-shots (Horn Cleat,
                                            # if_turn). Room-based in Action.
signal turn_tick(ctx: Dictionary)           # the recurring "a turn elapsed"
                                            # heartbeat. Fires once per turn in
                                            # deckbuilder/strategy and on the
                                            # real-time turn-tick timer in Action.
                                            # Drives recurring per-turn effects
                                            # (Happy Flower; the per-turn attack
                                            # window for Ornamental Fan / Shuriken).
signal turn_ended(ctx: Dictionary)

# --- Card events ---
signal card_drawn(ctx: Dictionary)          # ctx.card
signal card_played(ctx: Dictionary)         # ctx.card, ctx.target — fires BEFORE the
                                            # card's own effects resolve
signal card_resolved(ctx: Dictionary)       # ctx.card, ctx.target — fires AFTER the
                                            # card's effects land, before discard/exhaust.
                                            # Duplicator listens here to replay weapon
                                            # attacks so the extra hit follows the first.
signal card_exhausted(ctx: Dictionary)
signal card_discarded(ctx: Dictionary)

# --- Damage events ---
signal damage_dealt(ctx: Dictionary)        # ctx.source, ctx.target, ctx.amount
signal damage_taken(ctx: Dictionary)        # ctx.target, ctx.attacker, ctx.amount
signal health_lost(ctx: Dictionary)         # ctx.amount — the PLAYER's Health went
                                            # down, from any source anywhere in the
                                            # run: an enemy swing that got past the
                                            # Shields, the Health a failed try costs
                                            # (§3), an event's bill. Emitted once per
                                            # loss by GameState.change_hp, the single
                                            # choke point every drain funnels through.
                                            # NOT the same event as damage_taken: a
                                            # swing the Shields eat whole is damage
                                            # taken and no Health lost, and Piggy Bank
                                            # must not pay for it. Run-scope and
                                            # scene-less.
signal gold_gained(ctx: Dictionary)         # ctx.amount — the player's purse went UP,
                                            # from any source anywhere in the run: a
                                            # report's payout, an event, a relic, a
                                            # sold piece of loot. Emitted once per
                                            # gain by GameState.change_gold, on what
                                            # the purse ACTUALLY took. The mirror of
                                            # health_lost, and deliberately NOT on
                                            # set_gold: the run's opening purse is not
                                            # gold you obtained, and an undo putting a
                                            # number back is not a payout (Dragon
                                            # Fruit, §8.1). Run-scope and scene-less.
signal run_lost(ctx: Dictionary)            # ctx.attempt, ctx.goals_met — the player
                                            # pressed the button that logs a LOST RUN
                                            # at the game in play (§3). Emitted once
                                            # per tick by GameLoop2.log_attempt, before
                                            # the turn it costs is resolved, so what an
                                            # item grants here is standing when the
                                            # board swings. `goals_met` is how many
                                            # goals have been ticked off at this game
                                            # so far, which is what `if_goals=0` reads
                                            # (Ripple Basin). Run-scope and scene-less.
signal attack_landed(ctx: Dictionary)       # ctx.source, ctx.target — a melee/ranged
                                            # attack connected (block counts, miss/dodge
                                            # don't). Dead Eye's streak grows here.
signal attack_missed(ctx: Dictionary)       # ctx.source, ctx.target — a melee/ranged
                                            # attack whiffed (Blind). Dead Eye resets here.
signal enemy_killed(ctx: Dictionary)        # ctx.enemy
signal enemy_spawned(ctx: Dictionary)       # ctx.enemy — fired from CombatActor.from_enemy
                                            # after item modifiers (Alien Baby et al) apply

# --- Status events ---
signal status_applied(ctx: Dictionary)      # ctx.target, ctx.status, ctx.stacks
signal status_removed(ctx: Dictionary)

# --- Run lifecycle ---
signal game_selected(ctx: Dictionary)       # ctx.game_id, ctx.shields — a game was
                                            # picked off the offering and its shields
                                            # (the tries at it, §3) were granted.
                                            # Anchor hangs its +1 Shield here so the
                                            # extra try arrives before you play.
signal game_beaten(ctx: Dictionary)         # ctx.game_id
# --- The loot-passive hooks (docs/loot-passives.md §3) ------------------------
# Five moments the trinkets and passive cards named that the run had not. All
# run-scope and scene-less, all routed through GameState.fire_run_item_triggers,
# so a relic can hang off them exactly as a trinket does.
signal game_won(ctx: Dictionary)            # ctx.game_id — a game actually BEATEN:
                                            # the report said so and it was not an
                                            # escape. Narrower than game_beaten,
                                            # which is every game seen through, win
                                            # or lose. Emitted beside it by
                                            # Overworld2 (Isaac's Fork, Rocket, To
                                            # the Moon).
signal shop_entered(ctx: Dictionary)        # ctx.game_id — a shop's shelf was
                                            # opened where the player stands, once
                                            # per arrival (Overworld2.
                                            # _open_pending_shop). Not on a save
                                            # reload re-mounting it. Chaos the Clown.
signal boss_spawned(ctx: Dictionary)        # ctx.enemy, ctx.instance — a BOSS walked
                                            # onto the board, whatever put it there
                                            # (the Amulet, the capstone, a
                                            # revival, The Emperor). Fired from
                                            # GameLoop2._add_to_grid on a FRESH body
                                            # only, so a save load re-standing the
                                            # board does not re-fire it. Hairpin.
signal loot_used(ctx: Dictionary)           # ctx.entry — a piece of loot was SPENT
                                            # (LootSystem._spend), once per use and
                                            # never for its echoes. Not for a wand,
                                            # which spends a charge rather than
                                            # itself — the same line Echo Chamber
                                            # draws. Endless Nameless.
signal card_binned(ctx: Dictionary)         # ctx.card — a CARD of the loot kind was
                                            # dragged into the bin, from the pack or
                                            # off the floor (GameState.
                                            # discard_loot_at / Overworld2's floor
                                            # bin). Trading Card.
signal weapon_stunned(ctx: Dictionary)      # ctx.slot, ctx.instance, ctx.weapon — a
                                            # WEAPON's swing stunned one enemy
                                            # (WeaponSystem.swing), once per body.
                                            # King Bomber's `if_self` gold.
# A BODY YOUR WEAPON OR ATTACK CARD STUNNED (the owner, 22 Nov 2026: Envenom,
# "whenever dealing stun to an enemy" — weapons or attacks). ctx.instance and
# ctx.target are the body, ctx.source "weapon" or "attack". One per body.
signal enemy_stunned(ctx: Dictionary)
# The start of an enemy turn, once its ground has fired (Noxious Fumes). ctx.turn.
signal enemy_turn_started(ctx: Dictionary)
signal weapon_hit(ctx: Dictionary)          # ctx.slot, ctx.instance, ctx.weapon — a
                                            # WEAPON's strike covered one enemy,
                                            # stunned or not (WeaponSystem.swing),
                                            # once per body per strike. Bloody
                                            # Tear's `if_self` heal.
signal weapon_charged(ctx: Dictionary)      # ctx.slot, ctx.amount, ctx.weapon — a
                                            # charge LANDED on a weapon in the pack,
                                            # from any source (its goal, a penny, a
                                            # Hairpin). Once per charging, whatever
                                            # its size (GameState.charge_loot_entry).
                                            # Dumb Bell, Well-Done Steak.
signal game_perfected(ctx: Dictionary)      # ctx.game_id — a game won with no lost
                                            # run logged on this visit: the game
                                            # ranks' perfected visit (§20.1). Fired
                                            # by Overworld2 beside game_won.
                                            # Performance Based Health Insurance.
signal bomb_used(ctx: Dictionary)           # ctx.instance, ctx.enemy, ctx.hits,
                                            # ctx.destroyed — a Bomb was spent on
                                            # the battlefield (§4). Fired ONCE per
                                            # bomb by GameLoop2.bomb, however many
                                            # bodies the blast touched, so a
                                            # per-bomb payout can't be multiplied
                                            # by Brimstone Bombs' wider blast.
                                            # Run-scope and scene-less (Blood
                                            # Bombs' +1 Health).
signal floor_entered(ctx: Dictionary)       # ctx.game_id
signal item_acquired(ctx: Dictionary)       # ctx.item; ctx.copies when it is
                                            # Ultra Duplicator's copies, all
                                            # of them in one signal
signal item_lost(ctx: Dictionary)
# A USABLE ACTION was taken — a piece of pack loot used (zap and swing included)
# or a relic active fired; Echo copies are not (GameState.note_action, the count
# Normality holds to). Pain's hook: `action_taken: lose_hp 1`
# (docs/loot-passives.md §18). ctx is empty.
signal action_taken(ctx: Dictionary)
# THE GAME IS ENDING: fired by GameLoop2.beat_game at the step a status's bill
# lands (Burn), so the game's Temporary Shields still stand — a `take_damage` here
# can be blocked. Not on an escape. Decay and Regret ride it
# (docs/loot-passives.md §18, docs/turn-order.md §4). ctx.res is the report.
signal game_ending(ctx: Dictionary)
signal item_used(ctx: Dictionary)           # ctx.item — a USABLE consumable was activated
signal potion_used(ctx: Dictionary)          # ctx.potion — a potion was drunk or thrown.
                                            # Emitted once per use from
                                            # PotionSystem.notify_used (the single
                                            # choke point hit by every combat mode),
                                            # NOT once per affected target. Run-scope
                                            # and scene-less (Toy Ornithopter).
signal card_used(ctx: Dictionary)            # ctx.card — a CARD (the loot kind,
                                            # docs/cards-design.md) was played.
                                            # Emitted once per use from
                                            # CardSystem.notify_used, including
                                            # for a card that fizzled — it was
                                            # still spent. Not to be confused with
                                            # card_played above, which belongs to
                                            # the combat deck that no longer
                                            # exists.
signal card_obtained(ctx: Dictionary)        # ctx.card — a CARD (the loot kind)
                                            # ENTERED THE PACK: rolled off a report's
                                            # payout, taken off the battlefield floor,
                                            # bought, traded in. The pickup twin of
                                            # card_used, emitted once per card from
                                            # GameState._note_loot_gained — the choke
                                            # point every take funnels through — and
                                            # never for a card the pack had no room
                                            # for or for one restored by a save load
                                            # (Lucky Fysh, §8.1). Run-scope and
                                            # scene-less.
signal wand_used(ctx: Dictionary)            # ctx.wand — a WAND (the loot kind,
                                            # docs/wands-design.md) was zapped.
                                            # Emitted once per CHARGE from
                                            # WandSystem.notify_used, including for
                                            # a wand that fizzled — the charge was
                                            # still spent. The only loot signal
                                            # that can fire six times off one piece
                                            # of loot, which is what an item
                                            # watching it has to be priced against.
signal curse_applied(ctx: Dictionary)        # ctx.curse (CardData) — a curse
                                            # card was dealt (add_curse_card).
signal curse_removed(ctx: Dictionary)        # ctx.curse (CardData) — a curse
                                            # card was lifted off the run
                                            # (GameState.lift_curse_card).
signal curse_card_removed(ctx: Dictionary)   # ctx.card — a CURSE-type card left
                                            # the deck (Golden Beetle). Distinct
                                            # from curse_removed: a curse and a
                                            # curse CARD are separate things —
                                            # Death/Du-Vu/Vitality count curses
                                            # only, Golden Beetle counts both.
# A CHEST WAS OPENED (Bundle of Fireworks, the owner, 27 Dec 2026): off the reward
# table, out of the pack, or in a popup of its own. Once a chest, after its gold is
# paid and before its relics are shown. ctx.chest is the pack entry, {} for one
# that opened without ever being loot.
signal chest_opened(ctx: Dictionary)
signal chest_granted(ctx: Dictionary)        # ctx.count — N item-reward "chests"
                                            # were granted (Golden Beetle). The
                                            # overworld redeems pending chests
                                            # into item-choice reward screens.
@warning_ignore_restore("unused_signal")
