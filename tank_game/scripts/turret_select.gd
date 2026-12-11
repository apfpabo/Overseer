class_name TurretSelect
extends Control
## The "choose your turret" screen shown before each battle. Press 1, 2 or 3,
## or click a card. Emits `chosen` with the picked weapon.

signal chosen(weapon: Weapon)

const WEAPONS: Array[Weapon] = [
	preload("res://data/weapons/standard.tres"),
	preload("res://data/weapons/heavy.tres"),
	preload("res://data/weapons/autocannon.tres"),
]
const TEXT: Color = Color(0.95, 0.88, 0.7)
const DIM: Color = Color(0.7, 0.65, 0.55)

## Remembers the last pick between restarts (highlighted by default).
static var last_index: int = 0

var _cards: Array[PanelContainer] = []
var _done: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0.05, 0.04, 0.03, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	column.add_child(_label("CHOOSE YOUR TURRET", 20, TEXT, true))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	column.add_child(row)
	for i: int in WEAPONS.size():
		row.add_child(_card(i))
	column.add_child(_label("Press 1, 2 or 3 - or click a card", 11, DIM, true))
	# Centre the column on screen once its size is known.
	column.resized.connect(func() -> void:
		column.position = (size - column.size) * 0.5)
	_highlight(last_index)


func _card(i: int) -> PanelContainer:
	var w: Weapon = WEAPONS[i]
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(176, 150)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	card.add_child(box)
	box.add_child(_label("%d  %s" % [i + 1, w.display_name.to_upper()], 12, TEXT, false))
	var desc := _label(w.description, 10, DIM, false)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(160, 52)
	box.add_child(desc)
	# Simple stat bars (out of the best of the three).
	box.add_child(_stat("DAMAGE", float(w.damage + w.splash_damage) / 17.0))
	box.add_child(_stat("FIRE RATE", 0.13 / w.cooldown))
	box.add_child(_stat("TURRET SPEED", w.turret_turn_speed / 8.0))
	box.add_child(_stat("SHELL SPEED", w.shell_speed / 24.0))
	card.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			_pick(i))
	card.mouse_entered.connect(func() -> void: _highlight(i))
	_cards.append(card)
	return card


func _stat(stat_name: String, value: float) -> Control:
	var row := HBoxContainer.new()
	row.add_child(_label(stat_name, 9, DIM, false))
	row.get_child(0).custom_minimum_size = Vector2(78, 0)
	var bar := ColorRect.new()
	bar.color = Color(0.85, 0.7, 0.35)
	bar.custom_minimum_size = Vector2(maxf(4.0, 80.0 * clampf(value, 0.0, 1.0)), 5)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)
	return row


func _label(text: String, font_size: int, color: Color, centered: bool) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 3)
	if centered:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _highlight(index: int) -> void:
	for i: int in _cards.size():
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.12, 0.1, 0.08, 0.9) if i != index else Color(0.22, 0.18, 0.12, 0.95)
		style.border_color = Color(0.85, 0.7, 0.35) if i == index else Color(0.35, 0.3, 0.24)
		style.set_border_width_all(2 if i == index else 1)
		style.set_content_margin_all(8)
		_cards[i].add_theme_stylebox_override("panel", style)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.is_pressed():
		return
	match (event as InputEventKey).physical_keycode:
		KEY_1:
			_pick(0)
		KEY_2:
			_pick(1)
		KEY_3:
			_pick(2)
		KEY_ENTER, KEY_KP_ENTER:
			_pick(last_index)


func _pick(index: int) -> void:
	if _done:
		return
	_done = true
	last_index = index
	Sfx.play_ui(self, "select", -4.0)
	get_viewport().set_input_as_handled()
	chosen.emit(WEAPONS[index])
	queue_free()
