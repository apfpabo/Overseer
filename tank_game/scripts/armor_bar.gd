class_name ArmorBar
extends Control
## HUD in the top-left corner: armor bar, reload bar, weapon name, and a
## "REPAIRING" note while the crew patches the tank.

const TEXT: Color = Color(0.95, 0.88, 0.7)
const AT: Vector2 = Vector2(12.0, 24.0)
const WIDTH: float = 110.0

var tank: PlayerTank = null
var _time: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	var armor: float = 0.0
	var reload: float = 1.0
	if tank != null and is_instance_valid(tank):
		armor = clampf(float(tank.health) / float(tank.max_health), 0.0, 1.0)
		reload = tank.reload_fraction()
	# Armor: green when healthy, red when low.
	_text(font, "ARMOR", AT + Vector2(0, 7))
	var color: Color = Color(0.85, 0.25, 0.15).lerp(Color(0.45, 0.8, 0.3), armor)
	if armor < 0.3 and fmod(_time, 0.5) < 0.25:
		color = color.lightened(0.4)
	_bar(AT + Vector2(42, 1), armor, color, 7.0)
	# Reload.
	_text(font, "RELOAD", AT + Vector2(0, 19))
	_bar(AT + Vector2(42, 14), reload, Color(0.9, 0.75, 0.35) if reload >= 1.0 else Color(0.6, 0.5, 0.3), 4.0)
	if tank != null and is_instance_valid(tank):
		_text(font, tank.weapon.display_name.to_upper(), AT + Vector2(0, 31))
		if tank.repairing and fmod(_time, 0.8) < 0.55:
			_text(font, "+ FIELD REPAIRS", AT + Vector2(0, 43), Color(0.55, 0.9, 0.5))


func _bar(at: Vector2, value: float, color: Color, height: float) -> void:
	draw_rect(Rect2(at - Vector2(1, 1), Vector2(WIDTH + 2, height + 2)), Color(0, 0, 0, 0.75))
	draw_rect(Rect2(at, Vector2(WIDTH * value, height)), color)


func _text(font: Font, text: String, at: Vector2, color: Color = TEXT) -> void:
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color.BLACK)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, color)
