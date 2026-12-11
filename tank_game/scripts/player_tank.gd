class_name PlayerTank
extends Tank
## The tank you control. W/S drive, A/D turn, the turret follows the mouse,
## left click or Space fires. The crew patches the tank up when it has been
## out of combat for a while (up to FIELD_REPAIR_LIMIT of full armor).

const FIELD_REPAIR_DELAY: float = 6.0  # seconds without being hit
const FIELD_REPAIR_STEP: float = 1.2  # seconds per point of armor
const FIELD_REPAIR_LIMIT: float = 0.6  # fraction of full armor

## The camera used to work out where the mouse points on the ground.
var aim_camera: Camera3D = null
## False until a turret is chosen (and the battle starts).
var controls_enabled: bool = true
## True while the crew is repairing (shown on the HUD).
var repairing: bool = false
var _repair_left: float = 0.0
var _engine: AudioStreamPlayer3D = null


func _ready() -> void:
	super()
	_engine = Sfx.loop(self, "engine", -9.0)
	stopped_engine.connect(func() -> void:
		if _engine != null:
			_engine.queue_free()
			_engine = null)


func _physics_process(delta: float) -> void:
	super(delta)
	if is_wreck:
		return
	if not controls_enabled:
		drive_tank(0.0, 0.0, delta)
		return
	var drive: float = Input.get_axis("tank_back", "tank_forward")
	var turn: float = Input.get_axis("tank_right", "tank_left")
	# When reversing, flip steering so it feels like backing up a car.
	if drive < 0.0:
		turn = -turn
	drive_tank(drive, turn, delta)
	var aim_point: Variant = _mouse_on_ground()
	if aim_point != null:
		var to_mouse: Vector3 = (aim_point as Vector3) - global_position
		to_mouse.y = 0.0
		if to_mouse.length() > 0.1:
			aim_turret_toward(yaw_of(to_mouse), delta)
	if Input.is_action_pressed("tank_fire"):
		fire()
	_field_repair(delta)
	if _engine != null:
		# Engine revs with speed.
		var engine_load: float = clampf(absf(_speed) / move_speed + absf(_turn_rate) * 0.3, 0.0, 1.0)
		_engine.pitch_scale = lerpf(0.8, 1.45, engine_load)
		_engine.volume_db = lerpf(-11.0, -6.0, engine_load)


func _exit_tree() -> void:
	# Stop the engine loop before the tank goes away (avoids a leak warning on quit).
	if _engine != null:
		_engine.stop()
		_engine.stream = null


func _field_repair(delta: float) -> void:
	var limit: int = ceili(float(max_health) * FIELD_REPAIR_LIMIT)
	repairing = since_damage > FIELD_REPAIR_DELAY and health < limit
	if not repairing:
		_repair_left = FIELD_REPAIR_STEP
		return
	_repair_left -= delta
	if _repair_left <= 0.0:
		_repair_left = FIELD_REPAIR_STEP
		heal(1)
		Sfx.play(get_parent(), "repair", global_position, -12.0)


## Returns the point on the ground under the mouse, or null.
func _mouse_on_ground() -> Variant:
	if aim_camera == null:
		return null
	var mouse: Vector2 = get_viewport().get_mouse_position()
	var origin: Vector3 = aim_camera.project_ray_origin(mouse)
	var normal: Vector3 = aim_camera.project_ray_normal(mouse)
	return Plane(Vector3.UP, 0.0).intersects_ray(origin, normal)
