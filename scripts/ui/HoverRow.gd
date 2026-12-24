class_name HoverRow
extends HBoxContainer

# An HBoxContainer that renders a HoverCard instead of Godot's plain tooltip —
# the row-shaped twin of HoverPanel and HoverBox, for a hover that belongs to a
# ROW of controls (the Hunger pips in the header: the card hangs off the row,
# not off any one pip).

func _make_custom_tooltip(for_text: String) -> Object:
	return HoverCard.tip(self, for_text)
