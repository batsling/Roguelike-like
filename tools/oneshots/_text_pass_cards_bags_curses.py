#!/usr/bin/env python3
"""One-shot sheet editor: the text pass, Section 4 batch 3, cards, bags and
curses (docs/text-pass.md). Approved by the owner 21 Dec 2026.

Two rules changed with the words, at the owner's say:
  Furnace     Forge 1 after EVERY game you beat (was every 2): Effect too
  Alchemize   "gain a potion, then identify it": it now rolls among the potions
              the run has not identified (Data.roll_potion unknown_only)
Debt reads "When you beat a game", which is what it always did (game_beaten).
The curses with no effect of their own keep no sentence: their keywords say it.

WHY XML SURGERY AND NOT openpyxl: see tools/_xlsx_surgery.py.

Run once: python3 tools/oneshots/_text_pass_cards_bags_curses.py
"""

import os
import sys

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)
from _xlsx_surgery import Workbook, col_name  # noqa: E402

XLSX = os.path.join(TOOLS, "Roguelikes.xlsx")

CARDS = {
    "? Card": "Copy the effect of a Usable Item you pick",
    "2 of Clubs": "Double your Bombs, or Gain +2 if you have none",
    "2 of Diamonds": "Double your Gold, or Gain +2 if you have none",
    "2 of Spades": "Double your Keys, or Gain +2 if you have none",
    "After Image": "When you use a Card: Gain +1 Temporary Shield",
    "Alchemize": "Gain +1 random Potion, then identify it",
    "Barricade": "When a game ends, unspent Temporary Shields become Shields",
    "Bloodletting": "Lose 2 Health. Give 2 Charges to Chargeable Items or Loot you pick",
    "Blueprint": "Copies the loot to its right, if it can",
    "Bouncing Flask": "Apply 2 Poison to a random enemy, 3 times",
    "Bullseye": "Apply Stun 1 and 1 Marked to an enemy",
    "Chaos the Clown": "When you enter a shop: Gain +1 Scramble",
    "Cleave": "Apply Stun 1 to every enemy in a row",
    "Credit Card": "In a shop, you can spend down to -20 Gold",
    "Echo Form": "The first loot you use each game is used twice",
    "Envenom": "When your Weapon or Attack Stuns an enemy: apply 1 Poison to it",
    "Exhume": "Put a destroyed Loot back in your pack",
    "Fiend Fire": "Destroy all other loot in this row. Apply Stun 1 to an enemy for each one destroyed",
    "Finisher": "Apply Stun 1 for each other Card you used this game",
    "Furnace": "When you beat a game: Forge 1",
    "IV - The Emperor": "Spawn a random Boss of this game's type and Difficulty",
    "Nightmare": "Destroy 1 Loot. Start of your next game: Gain 3 copies of it",
    "Noxious Fumes": "Start of every enemy turn: apply 1 Poison to every enemy in the 2 columns nearest you",
    "Offering": "Lose 6 Health. Give 4 Charges to Chargeable Items or Loot you pick, and Gain +3 random Cards",
    "Queen of Hearts": "Gain +1 to +20 Health, at random",
    "Reaper": "Apply 1 Stun to all enemies. Gain +1 Health for each enemy hit",
    "Rocket": "When you beat a game: Gain +1 Gold, and +2 more for every Boss you've defeated",
    "Second Wind": "Destroy all other loot in this row. Gain +2 Temporary Shield for each one destroyed",
    "Stack": "Gain +1 Temporary Shield for each other Card you used this game",
    "To the Moon": "When you beat a game: Gain +1 Gold for every 5 Gold you have",
    "Trading Card": "Once a game, when you destroy a card: Gain +2 Gold",
    "VIII - Justice": "Gain +1 Key, +1 Bomb, +1 Health and +1 Gold",
}
CARD_EFFECTS = {"Furnace": "game_won: forge 1"}

BAGS = {
    "Fanny Pack (Backpack Battles)": "When Loot in this bag gains a Charge: +10% chance to gain 1 more",
    "Holdall": "Start of game: Gain +1 Temporary Shield for every 2 Unidentified Loot in this bag",
    "Potion Belt": "The first potion used from this bag each game: Gain +1 random Buff. Every 4 potions used from it: lose 1 random Debuff",
    "Protective Purse": "Start of game: Gain +1 Temporary Shield",
}

CURSES = {
    "Debt": "When you beat a game: Lose 2 Gold",
    "Decay": "End of every game: Take 1 damage. A Shield can block it",
    "Pain": "When you use loot or an active item: Lose 1 Health",
    "Regret": "End of every game: Lose 1 Health for every 2 pieces of loot in your pack and on the board",
    "Normality": "You can use at most 3 loot or active items each game",
}


# ONE replace_cells per sheet per session: a second call on the same sheet
# starts again from the sheet as it was opened and drops the first one's cells.
def _cells(wb, sheet, columns):
    grid = wb.read_grid(sheet)
    edits = {}
    for column, rows in columns.items():
        c = grid[0].index(column)
        for name, text in rows.items():
            r = next(i for i, row in enumerate(grid) if row and row[0] == name)
            edits["%s%d" % (col_name(c), r + 1)] = text
    return wb.replace_cells(sheet, edits)


def main():
    with Workbook(XLSX) as wb:
        print("cards: %d" % _cells(wb, "cards", {"Description": CARDS, "Effect": CARD_EFFECTS}))
        print("bags: %d" % _cells(wb, "bags", {"Description": BAGS}))
        print("curses: %d" % _cells(wb, "curses", {"Description": CURSES}))


if __name__ == "__main__":
    main()
