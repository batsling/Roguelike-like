class_name CountStepper
extends HBoxContainer

# HOW MANY OF ONE THING, when a question asks for several (the owner, 5 Dec 2026:
# "if the player is prompted to select multiple items at a time, I'd like the
# player to have a number selector of how many of a certain item they can
# select"). A "-  2  +" under, or beside, something that stands for several
# identical copies: a stack of relics on the strip (OwnedPick), a row of a list
# picker (LootUseModal). Picking 3 of 40 Lunches is three presses of + on one
# tile, not three tiles found among forty. Which things count as identical is
# PackStrip.identical_key, so the strip and the lists agree.
#
# It is only the number. What the number means (which copies are taken, what the
# total across every row may come to) belongs to whoever made it: it says what
# the player asked for through `changed`, and the owner answers by moving it with
# `set_value` and `set_limit` — or, on the strip, by drawing a new one.
#
# The bounds are 0 and `hi`, and `hi` is the owner's to keep honest: the most this
# row could hold given what the rest of the question has already taken. A + that
# would go past it is disabled rather than refused after the press.

signal changed(value: int)

var value: int = 0
var hi: int = 1

var _minus: Button = null
var _plus: Button = null
var _label: Label = null

# `height` 0 is an ordinary row (a list picker); the strip passes its Use button's
# height so the stepper takes exactly the place a Use button would.
static func make(start: int, limit: int, accent: Color = UITheme.ACCENT,
		height: int = 0) -> CountStepper:
	var s := CountStepper.new()
	s.hi = maxi(0, limit)
	s.value = clampi(start, 0, s.hi)
	s._build(accent, height)
	return s

func _build(accent: Color, height: int) -> void:
	add_theme_constant_override("separation", UITheme.GAP_HAIR)
	alignment = BoxContainer.ALIGNMENT_CENTER
	var small: bool = height > 0
	var font_size: int = UITheme.FONT_MICRO if small else UITheme.FONT_TEXT
	var side: Vector2 = Vector2(height, height) if small else Vector2(28, 26)
	_minus = _step_button("-", -1, accent, side, font_size, small)
	add_child(_minus)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", font_size)
	_label.add_theme_color_override("font_color", accent.lerp(Color.WHITE, 0.55))
	if small:
		_label.add_theme_font_override("font", UITheme.tight_font())
	# Wide enough for two digits, so the buttons do not move as the count grows.
	_label.custom_minimum_size = Vector2(side.x, side.y)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	_plus = _step_button("+", 1, accent, side, font_size, small)
	add_child(_plus)
	_sync()

func _step_button(text: String, step: int, accent: Color, side: Vector2,
		font_size: int, small: bool) -> Button:
	var b := Button.new()
	b.name = "Less" if step < 0 else "More"
	b.text = text
	b.custom_minimum_size = side
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", font_size)
	if small:
		# The Use button's plates: no padding, or a 12px button stands 25px tall.
		b.add_theme_font_override("font", UITheme.tight_font())
		b.add_theme_stylebox_override("normal",
			UITheme.flat(accent.lerp(UITheme.BG, 0.7), 3, 0, 1, accent))
		b.add_theme_stylebox_override("hover",
			UITheme.flat(accent.lerp(UITheme.BG, 0.5), 3, 0, 1, accent))
		b.add_theme_stylebox_override("pressed",
			UITheme.flat(accent.lerp(UITheme.BG, 0.4), 3, 0, 1, accent))
		b.add_theme_stylebox_override("disabled",
			UITheme.flat(UITheme.PANEL, 3, 0, 1, UITheme.BORDER))
	b.tooltip_text = "One fewer" if step < 0 else "One more"
	b.pressed.connect(func(): _step(step))
	return b

func _step(step: int) -> void:
	var next: int = clampi(value + step, 0, hi)
	if next == value:
		return
	value = next
	_sync()
	changed.emit(value)

# Moved by the owner: no `changed`, since the owner already knows.
func set_value(v: int) -> void:
	value = clampi(v, 0, hi)
	_sync()

func set_limit(limit: int) -> void:
	hi = maxi(0, limit)
	value = mini(value, hi)
	_sync()

func _sync() -> void:
	if _label == null:
		return
	_label.text = str(value)
	_minus.disabled = value <= 0
	_plus.disabled = value >= hi
