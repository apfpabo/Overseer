extends Node3D
## Builds the desert map, spawns the player and waves of enemy tanks, and runs the HUD.

const PLAYER_START: Vector3 = Vector3(3.0, 0.0, 11.25)
const ENEMY_SPAWNS: Array[Vector3] = [
	Vector3(37.0, 0.0, 3.0), Vector3(37.0, 0.0, 8.2), Vector3(37.0, 0.0, 14.4),
	Vector3(37.0, 0.0, 19.6), Vector3(34.6, 0.0, 11.25), Vector3(34.4, 0.0, 2.4),
]
const WAVE_DELAY: float = 2.5
const PLAYER_ARMOR: int = 28
const WAVE_CLEAR_REPAIR: int = 4
## Chance a destroyed enemy leaves a repair kit, and how often kits appear.
const KIT_DROP_CHANCE: float = 0.35
const KIT_INTERVAL: float = 25.0
const MAX_KITS: int = 3
## Enemy kinds: their gun, armor, speed and paint.
const ENEMY_TYPES: Dictionary = {
	"light": {"weapon": preload("res://data/weapons/autocannon.tres"), "armor": 8, "speed": 4.3,
		"hull": Color(0.36, 0.33, 0.27), "turret": Color(0.4, 0.37, 0.3), "burst": 4, "damage": 1, "spread": 0.08},
	"medium": {"weapon": preload("res://data/weapons/standard.tres"), "armor": 14, "speed": 3.4,
		"hull": Color(0.25, 0.27, 0.31), "turret": Color(0.29, 0.31, 0.35), "burst": 0, "damage": 2, "spread": 0.05},
	"heavy": {"weapon": preload("res://data/weapons/heavy.tres"), "armor": 26, "speed": 2.4,
		"hull": Color(0.17, 0.18, 0.2), "turret": Color(0.21, 0.22, 0.24), "burst": 0, "damage": 5, "spread": 0.04},
}
## Enemies reload slower than the player (and hit softer: see "damage").
const ENEMY_RELOAD_SCALE: float = 1.8

var player: PlayerTank = null
var camera: FollowCamera = null
var wave: int = 0
var score: int = 0
var enemies_alive: int = 0
var game_over: bool = false
var _next_wave_in: float = -1.0
var _kit_timer: float = 20.0
var _started: bool = false

var _hud_label: Label
var _hud_layer: CanvasLayer
var _armor_bar: ArmorBar
var _message_label: Label


func _ready() -> void:
	randomize()
	Engine.time_scale = 1.0  # in case a restart happened mid hit-stop
	Sfx.build_all()
	_setup_input()
	_build_world()
	_build_hud()
	_spawn_player()
	# Pick a turret first; the battle starts once one is chosen.
	var picker := TurretSelect.new()
	picker.chosen.connect(_on_turret_chosen)
	_hud_layer.add_child(picker)


func _on_turret_chosen(w: Weapon) -> void:
	player.set_weapon(w)
	player.controls_enabled = true
	_started = true
	_start_wave()


func _exit_tree() -> void:
	Sfx.release()


func _process(delta: float) -> void:
	if _next_wave_in > 0.0:
		_next_wave_in -= delta
		if _next_wave_in <= 0.0:
			_start_wave()
	if _started and not game_over:
		_kit_timer -= delta
		if _kit_timer <= 0.0:
			_kit_timer = KIT_INTERVAL
			if get_tree().get_nodes_in_group("repair_kits").size() < MAX_KITS:
				var spot: Vector3 = NavGrid.random_open_point()
				if spot != Vector3.INF:
					RepairKit.spawn(self, spot)
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("tank_restart"):
		get_tree().reload_current_scene()
	elif event.is_action_pressed("ui_cancel"):
		get_tree().quit()
	elif event is InputEventKey and event.is_pressed() and (event as InputEventKey).physical_keycode == KEY_M:
		AudioServer.set_bus_mute(0, not AudioServer.is_bus_mute(0))


# --- Setup ---------------------------------------------------------------

func _setup_input() -> void:
	_add_key_action("tank_forward", [KEY_W, KEY_UP])
	_add_key_action("tank_back", [KEY_S, KEY_DOWN])
	_add_key_action("tank_left", [KEY_A, KEY_LEFT])
	_add_key_action("tank_right", [KEY_D, KEY_RIGHT])
	_add_key_action("tank_fire", [KEY_SPACE])
	_add_key_action("tank_restart", [KEY_R])
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event("tank_fire", click)


func _add_key_action(action: String, keys: Array[Key]) -> void:
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action)
	for key: Key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		InputMap.action_add_event(action, ev)


func _build_world() -> void:
	add_child(DesertMap.new())
	# Bird's-eye camera that follows the player (its target is set on spawn).
	camera = FollowCamera.new()
	camera.map_size = DesertMap.SIZE
	add_child(camera)
	camera.make_current()
	add_child(ScreenGrit.new())
	var nav := NavGrid.new()
	add_child(nav)
	# Scan the map for pathfinding once the physics world has all the walls in it.
	# (Everything above is already set up; this part finishes one frame later.)
	await get_tree().physics_frame
	nav.key_points.assign([PLAYER_START] + ENEMY_SPAWNS)
	nav.build(get_world_3d().direct_space_state, DesertMap.SIZE, PLAYER_START)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10  # above the screen grit overlay
	add_child(layer)
	_hud_layer = layer
	_armor_bar = ArmorBar.new()
	layer.add_child(_armor_bar)
	_hud_label = Label.new()
	_hud_label.position = Vector2(12.0, 6.0)
	_hud_label.add_theme_font_size_override("font_size", 11)
	_hud_label.add_theme_color_override("font_color", Color(0.95, 0.88, 0.7))
	_hud_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud_label.add_theme_constant_override("outline_size", 3)
	layer.add_child(_hud_label)
	_message_label = Label.new()
	_message_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_message_label.add_theme_font_size_override("font_size", 22)
	_message_label.add_theme_color_override("font_color", Color(0.95, 0.88, 0.7))
	_message_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_message_label.add_theme_constant_override("outline_size", 5)
	_message_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_message_label)
	var markers := EnemyMarkers.new()
	markers.camera = camera
	markers.game = self
	layer.add_child(markers)


# --- Tanks ---------------------------------------------------------------

func _spawn_player() -> void:
	player = PlayerTank.new()
	player.team = "player"
	player.max_health = PLAYER_ARMOR
	player.controls_enabled = false
	player.position = PLAYER_START
	player.rotation.y = -PI * 0.5  # face right
	player.collision_layer = 2
	player.collision_mask = 1 | 4
	player.aim_camera = camera
	camera.target = player
	player.died.connect(_on_player_died)
	add_child(player)


func _start_wave() -> void:
	if game_over:
		return
	wave += 1
	if wave > 1 and player != null:
		player.heal(WAVE_CLEAR_REPAIR)
	var count: int = mini(wave + 1, ENEMY_SPAWNS.size())
	var spots: Array[Vector3] = ENEMY_SPAWNS.duplicate()
	spots.shuffle()
	for i: int in count:
		_spawn_enemy(spots[i], _pick_enemy_type())
	_show_message("WAVE %d" % wave, 1.5)
	Sfx.play_ui(self, "wave", -6.0)


## Mix of enemy kinds: only medium tanks at first, then light and heavy ones.
func _pick_enemy_type() -> String:
	if wave <= 1:
		return "medium"
	var roll: float = randf()
	var heavy_chance: float = clampf(0.12 * float(wave - 2), 0.0, 0.35)
	if roll < heavy_chance:
		return "heavy"
	if roll < heavy_chance + 0.4:
		return "light"
	return "medium"


func _spawn_enemy(at: Vector3, kind: String) -> void:
	var t: Dictionary = ENEMY_TYPES[kind]
	var enemy := EnemyTank.new()
	enemy.team = "enemy"
	# Tougher after wave 3.
	enemy.max_health = int(round(float(t["armor"]) * (1.0 + 0.08 * float(maxi(wave - 3, 0)))))
	enemy.move_speed = float(t["speed"]) + 0.08 * float(mini(wave, 8))
	enemy.weapon = t["weapon"]
	enemy.damage_override = t["damage"]
	enemy.damage_scale = float(t["damage"]) / float(enemy.weapon.damage)  # scales splash too
	enemy.cooldown_scale = ENEMY_RELOAD_SCALE
	enemy.extra_spread = t["spread"]
	enemy.burst_size = t["burst"]
	enemy.hull_color = t["hull"]
	enemy.turret_color = t["turret"]
	enemy.position = at
	enemy.rotation.y = PI * 0.5  # face left, toward the player's side
	enemy.collision_layer = 4
	enemy.collision_mask = 1 | 2 | 4
	enemy.target = player
	enemy.died.connect(_on_enemy_died)
	add_child(enemy)
	# Enemy turrets turn slower than the player's.
	enemy.turret_turn_speed = enemy.weapon.turret_turn_speed * 0.45
	enemies_alive += 1


func _on_enemy_died(tank: Tank) -> void:
	enemies_alive -= 1
	score += 100 if tank.max_health < 20 else 200
	if randf() < KIT_DROP_CHANCE:
		# Thrown clear of the wreck, toward the player's side.
		var away: Vector3 = Vector3.LEFT
		if player != null and is_instance_valid(player):
			away = (player.global_position - tank.global_position).normalized()
		RepairKit.spawn(self, tank.global_position + away * 1.5)
	if enemies_alive <= 0 and not game_over:
		_show_message("WAVE %d CLEARED" % wave, WAVE_DELAY)
		Sfx.play_ui(self, "clear", -6.0)
		_next_wave_in = WAVE_DELAY


func _on_player_died(_tank: Tank) -> void:
	game_over = true
	player = null
	_next_wave_in = -1.0
	_show_message("DESTROYED\nWave %d  -  Score %d\nPress R to restart" % [wave, score], 0.0)
	Sfx.play_ui(self, "lose", -4.0)


# --- HUD -----------------------------------------------------------------

func _update_hud() -> void:
	_hud_label.text = "WAVE %d   ENEMIES %d   SCORE %d" % [wave, enemies_alive, score]
	_armor_bar.tank = player if player != null and is_instance_valid(player) else null


## Shows a big centered message. A duration of 0 keeps it on screen.
func _show_message(text: String, duration: float) -> void:
	_message_label.text = text
	if duration > 0.0:
		get_tree().create_timer(duration).timeout.connect(func() -> void:
			if _message_label.text == text:
				_message_label.text = "")
