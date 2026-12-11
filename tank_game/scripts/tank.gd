class_name Tank
extends CharacterBody3D
## Shared code for every tank: 3D model, movement, turret, shooting, health.
## Tanks drive on the flat ground (Y = 0). The hull faces -Z when rotation.y is 0.
## The 3D model is built from boxes and cylinders in code (see _build_model).
## A destroyed tank stays on the map as a burnt-out wreck that blocks movement and shots.

signal health_changed(current: int, maximum: int)
signal died(tank: Tank)
signal stopped_engine

const MUZZLE_HEIGHT: float = 0.68
const MUZZLE_DISTANCE: float = 1.55
const TREAD_SPACING: float = 0.12
const TREADS_PER_TRACK: int = 10
const TREAD_RUN: float = TREAD_SPACING * TREADS_PER_TRACK
const BARREL_REST_Z: float = -0.42
const RECOIL_DISTANCE: float = 0.2
const DUST_INTERVAL: float = 0.09
const TRACK_MARK_STEP: float = 0.32
const WRECK_BURN_TIME: float = 14.0
const WRECK_LAYER: int = 8  # blocks shells and sight, but not tanks
const SAND_DUST: Color = Color(0.72, 0.62, 0.46)
const DEFAULT_WEAPON: Weapon = preload("res://data/weapons/standard.tres")
## How quickly the tank speeds up / slows down (m/s per second). Lower = heavier.
const ACCELERATION: float = 4.2
const BRAKING: float = 8.0
## How quickly turning ramps up (per second).
const TURN_RAMP: float = 5.0
const SWAY_STIFFNESS: float = 90.0
const SWAY_DAMPING: float = 9.0
## Armor: damage multiplier by the side that was hit (front is thickest).
const ZONE_DAMAGE: Dictionary = {"front": 0.6, "side": 1.0, "rear": 1.6}
## Half the hull's width and length (to tell which plate a shell touched).
const HULL_HALF: Vector2 = Vector2(0.55, 0.75)
## Shells striking a plate flatter than this angle (degrees from straight-on)
## tend to glance off. Rear armor never deflects.
const RICOCHET_ANGLE: Dictionary = {"front": 42.0, "side": 56.0}

@export var team: String = "player"
@export var max_health: int = 5
@export var move_speed: float = 5.0  # meters per second
@export var turn_speed: float = 2.3  # radians per second
@export var turret_turn_speed: float = 6.0  # radians per second
## Multiplies the weapon's reload time (enemies reload slower).
@export var cooldown_scale: float = 1.0
@export var hull_color: Color = Color(0.27, 0.34, 0.16)
@export var turret_color: Color = Color(0.31, 0.38, 0.18)

var health: int = 0
## Turret direction in the world (a yaw angle), independent of the hull.
var turret_yaw: float = 0.0
## True once the tank is destroyed: it no longer moves, shoots or takes damage.
var is_wreck: bool = false
var _cooldown_left: float = 0.0
var _flash_left: float = 0.0
var _track_offset: float = 0.0
var _dust_left: float = 0.0
var _mark_distance: float = 0.0
var _burn_left: float = 0.0
var _fire_light: MeshInstance3D = null  # firelight glow on the ground
var _fire: Node3D = null
var _damage_smoke: CPUParticles3D = null
var _fire_sound: AudioStreamPlayer3D = null

## The gun this tank carries (data in data/weapons/).
var weapon: Weapon = DEFAULT_WEAPON
## Multiplies the damage this tank deals (enemies hit a bit softer).
var damage_scale: float = 1.0
## If set (above 0), every direct hit does exactly this much damage.
var damage_override: int = 0
## Extra random aim error added to the weapon's own (enemies).
var extra_spread: float = 0.0
## Seconds since this tank last took damage.
var since_damage: float = 999.0

var _turret: Node3D
var _barrel: Node3D
var _body: Node3D
var _mats: Dictionary = {}
var _muzzle_distance: float = MUZZLE_DISTANCE
var _speed: float = 0.0  # current forward speed (m/s), changes gradually
var _turn_rate: float = 0.0  # current turn rate (-1..1), changes gradually
var _push: Vector3 = Vector3.ZERO  # recoil shove, fades out
var _sway: Vector2 = Vector2.ZERO  # body tilt: x = pitch, y = roll
var _sway_vel: Vector2 = Vector2.ZERO
var _recoil: float = 0.0
var _hull_mat: StandardMaterial3D
var _turret_mat: StandardMaterial3D
var _trim_mat: StandardMaterial3D
var _treads: Array[MeshInstance3D] = []


## Converts a flat direction into a yaw angle (rotation.y).
static func yaw_of(dir: Vector3) -> float:
	return atan2(-dir.x, -dir.z)


## Converts a yaw angle into a flat direction.
static func dir_of(yaw: float) -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


## Places a burnt-out tank hulk as map scenery (cover).
static func make_hulk(parent: Node3D, at: Vector3, yaw: float, turret_offset: float) -> Tank:
	var hulk := Tank.new()
	hulk.position = at
	hulk.rotation.y = yaw
	parent.add_child(hulk)
	hulk.turret_yaw = yaw + turret_offset
	hulk.become_wreck(false)
	return hulk


func _ready() -> void:
	health = max_health
	turret_yaw = rotation.y
	turret_turn_speed = weapon.turret_turn_speed
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.1, 1.0, 1.5)
	shape.shape = box
	shape.position.y = 0.5
	add_child(shape)
	_build_model()


func _physics_process(delta: float) -> void:
	_turret.rotation.y = turret_yaw - rotation.y
	if is_wreck:
		_update_wreck(delta)
		return
	_cooldown_left = maxf(_cooldown_left - delta, 0.0)
	since_damage += delta
	var flashing: bool = _flash_left > 0.0
	if flashing:
		_flash_left -= delta
	_hull_mat.albedo_color = Color.WHITE if flashing else hull_color
	_turret_mat.albedo_color = Color.WHITE if flashing else turret_color
	_update_treads()
	# Badly damaged tanks trail smoke from the engine deck.
	if health * 3 <= max_health and _damage_smoke == null:
		_damage_smoke = FX.damage_smoke(self, Vector3(0.0, 0.7, 0.5))


## Drives the hull. `drive` is -1..1 (back/forward). `turn` is -1..1,
## positive turns left (counter-clockwise seen from above).
func drive_tank(drive: float, turn: float, delta: float) -> void:
	if is_wreck:
		return
	# Heavy: speed and turning change gradually instead of instantly.
	var top: float = move_speed if drive >= 0.0 else move_speed * 0.6
	var want: float = drive * top
	var rate: float = ACCELERATION if absf(want) > absf(_speed) and signf(want) == signf(_speed) or is_zero_approx(_speed) else BRAKING
	var old_speed: float = _speed
	_speed = move_toward(_speed, want, rate * delta)
	_turn_rate = move_toward(_turn_rate, turn, TURN_RAMP * delta)
	rotation.y += _turn_rate * turn_speed * delta
	# Nose lifts when speeding up and dips when braking.
	_sway_vel.x += (_speed - old_speed) * 0.7
	var speed: float = absf(_speed)
	_push = _push.move_toward(Vector3.ZERO, 6.0 * delta)
	velocity = dir_of(rotation.y) * _speed + _push
	var before: Vector3 = global_position
	move_and_slide()
	if get_real_velocity().length() < absf(_speed) * 0.3:
		_speed *= 0.9  # pushing against a wall: lose speed
	position.y = 0.0
	_crush_obstacles()
	_track_offset = fposmod(_track_offset + signf(_speed) * speed * delta, TREAD_SPACING)
	# Turning in place also moves the treads a little.
	_track_offset = fposmod(_track_offset + absf(turn) * 0.3 * delta, TREAD_SPACING)
	_leave_traces(global_position.distance_to(before), absf(turn), delta)


## Driving into crates, sandbags, palms, poles or drums flattens them.
func _crush_obstacles() -> void:
	for i: int in get_slide_collision_count():
		var other: Object = get_slide_collision(i).get_collider()
		if other is Block:
			var block: Block = other
			if block.kind in [Block.Kind.CRATE, Block.Kind.TOPPLE, Block.Kind.SANDBAG, Block.Kind.EXPLOSIVE]:
				block.crush(global_position)


## Dust kicked up behind the tracks, and track marks pressed into the sand.
func _leave_traces(moved: float, turning: float, delta: float) -> void:
	if moved < 0.001 and turning < 0.01:
		return
	_mark_distance += moved + turning * 0.15 * delta
	if _mark_distance >= TRACK_MARK_STEP:
		_mark_distance = 0.0
		for side: float in [-1.0, 1.0]:
			TrackMarks.add(global_position + global_basis * Vector3(side * 0.42, 0.0, 0.0), rotation.y)
	if moved / maxf(delta, 0.0001) > 1.5:
		_dust_left -= delta
		if _dust_left <= 0.0:
			_dust_left = DUST_INTERVAL
			var side: float = -1.0 if randf() < 0.5 else 1.0
			var at: Vector3 = global_position + global_basis * Vector3(side * 0.42, 0.25, 0.85)
			Smoke.spawn(get_parent(), at, SAND_DUST, 0.8)


## Turns the turret toward a world yaw angle, limited by turret_turn_speed.
func aim_turret_toward(target_yaw: float, delta: float) -> void:
	var diff: float = wrapf(target_yaw - turret_yaw, -PI, PI)
	var step: float = turret_turn_speed * delta
	turret_yaw += clampf(diff, -step, step)


## 0 just after firing, 1 when ready to fire again.
func reload_fraction() -> float:
	var full: float = weapon.cooldown * cooldown_scale
	return clampf(1.0 - _cooldown_left / maxf(full, 0.001), 0.0, 1.0)


func can_fire() -> bool:
	return _cooldown_left <= 0.0 and not is_wreck


func fire() -> void:
	if not can_fire():
		return
	_cooldown_left = weapon.cooldown * cooldown_scale
	_recoil = RECOIL_DISTANCE * clampf(weapon.recoil_push, 0.3, 1.4)
	var aim: float = turret_yaw + randfn(0.0, weapon.spread + extra_spread)
	var dir: Vector3 = dir_of(aim)
	var shell := Shell.new()
	shell.team = team
	shell.damage = damage_override if damage_override > 0 else maxi(int(round(float(weapon.damage) * damage_scale)), 1)
	shell.splash_radius = weapon.splash_radius
	shell.splash_damage = int(round(float(weapon.splash_damage) * damage_scale))
	shell.size = weapon.shell_scale
	shell.velocity = dir * weapon.shell_speed
	shell.position = global_position + dir * _muzzle_distance + Vector3.UP * MUZZLE_HEIGHT
	get_parent().add_child(shell)
	FX.muzzle_blast(get_parent(), shell.position - dir * 0.15, dir, weapon.shell_scale, weapon.shake if team == "player" else weapon.shake * 0.4)
	Sfx.play(get_parent(), weapon.sound, shell.position, 0.0 if team == "player" else -3.0)
	# Recoil: shove the tank back and rock the body away from the gun.
	_push -= dir * weapon.recoil_push
	if team == "player":
		FollowCamera.kick(-dir * weapon.shake * 1.4)
	var local: Vector3 = global_basis.inverse() * dir
	_sway_vel += Vector2(-local.z, local.x) * weapon.recoil_push * 0.6


func take_damage(amount: int) -> void:
	if health <= 0 or is_wreck:
		return
	health -= amount
	since_damage = 0.0
	_flash_left = 0.12
	health_changed.emit(health, max_health)
	if health <= 0:
		FX.explosion(get_parent(), global_position + Vector3.UP * 0.4, 1.0)
		Sfx.play(get_parent(), "explosion", global_position, 2.0)
		died.emit(self)
		become_wreck(true)


## A shell hit. Works out which armor plate was struck (front, side or rear)
## from where the shell touched the hull, whether it glanced off (ricochet)
## and how much damage gets through. `shell_size` 1 = standard shell (big
## shells ricochet less, small ones more). Returns {"ricochet": bool,
## "normal": Vector3 (the plate's outward direction), "zone": String}.
func take_hit(amount: int, shell_velocity: Vector3, hit_pos: Vector3, shell_size: float) -> Dictionary:
	var result: Dictionary = {"ricochet": false, "normal": Vector3.ZERO, "zone": "side"}
	if health <= 0 or is_wreck:
		return result
	var travel: Vector3 = shell_velocity
	travel.y = 0.0
	if travel.length() < 0.001:
		take_damage(amount)
		return result
	# Everything in the tank's own frame (front is -Z, hull 1.1 x 1.5 m).
	var incoming: Vector3 = (global_basis.inverse() * -travel.normalized())
	incoming.y = 0.0
	incoming = incoming.normalized()
	var p: Vector3 = to_local(hit_pos)
	var plate: Vector3
	if absf(p.x) / HULL_HALF.x > absf(p.z) / HULL_HALF.y:
		plate = Vector3(signf(p.x), 0.0, 0.0)
	else:
		plate = Vector3(0.0, 0.0, signf(p.z) if p.z != 0.0 else -1.0)
	if plate.dot(incoming) <= 0.05:
		# The shell can't have come through that face; use the face it points at.
		plate = Vector3(signf(incoming.x), 0.0, 0.0) if absf(incoming.x) > absf(incoming.z) else Vector3(0.0, 0.0, signf(incoming.z))
	var zone: String = "side"
	if plate.z < -0.5:
		zone = "front"
	elif plate.z > 0.5:
		zone = "rear"
	result["zone"] = zone
	result["normal"] = (global_basis * plate).normalized()
	# Ricochet: the flatter the angle against the plate, the likelier a bounce.
	var incidence_deg: float = rad_to_deg(acos(clampf(incoming.dot(plate), -1.0, 1.0)))
	var limit: float = float(RICOCHET_ANGLE.get(zone, 90.0)) + (shell_size - 1.0) * 15.0
	# The impact shoves the tank and rocks it on its suspension.
	var kick: float = 0.5 * shell_size * shell_size
	var local_travel: Vector3 = -incoming
	if zone != "rear" and randf() < smoothstep(limit - 6.0, limit + 6.0, incidence_deg):
		result["ricochet"] = true
		_sway_vel += Vector2(local_travel.z, -local_travel.x) * kick * 0.4
		return result
	_push += travel.normalized() * kick * 2.2
	_sway_vel += Vector2(local_travel.z, -local_travel.x) * kick * 1.6
	# Damage through the plate; fractions become a chance of one more point.
	var raw: float = float(amount) * float(ZONE_DAMAGE[zone])
	var dealt: int = int(raw) + (1 if randf() < raw - floorf(raw) else 0)
	if dealt > 0:
		take_damage(dealt)
	return result


## Restores armor (repair kits, field repairs).
func heal(amount: int) -> void:
	if is_wreck:
		return
	health = mini(health + amount, max_health)
	health_changed.emit(health, max_health)
	if health * 3 > max_health and _damage_smoke != null:
		_damage_smoke.queue_free()
		_damage_smoke = null


## Turns this tank into a blackened wreck. If `burning`, it smokes and
## flickers with fire for a while.
func become_wreck(burning: bool) -> void:
	is_wreck = true
	team = "wreck"
	health = 0
	velocity = Vector3.ZERO
	collision_layer = 1  # now counts as scenery: blocks tanks and shells
	collision_mask = 0
	NavGrid.refresh_area(global_position, 1.0)
	if not NavGrid.all_connected():
		# This wreck would wall off part of the map: let tanks squeeze past it
		# (it still stops shells and blocks line of sight).
		collision_layer = WRECK_LAYER
		NavGrid.refresh_area(global_position, 1.0)
	_hull_mat.albedo_color = Color(0.09, 0.08, 0.07)
	_turret_mat.albedo_color = Color(0.11, 0.1, 0.09)
	_trim_mat.albedo_color = Color(0.06, 0.05, 0.05)
	_turret.position.y += 0.02
	_turret.rotation.z = randf_range(-0.12, 0.12)  # knocked off its ring
	_barrel.rotation.x = randf_range(-0.25, -0.05)  # barrel drooping
	for child: Node in get_children():
		if child is HealthBar:
			child.queue_free()
	if _damage_smoke != null:
		_damage_smoke.queue_free()  # the wreck fire's smoke takes over
		_damage_smoke = null
	if burning:
		_burn_left = WRECK_BURN_TIME
		_fire = FX.fire(self, Vector3(0.0, 0.6, 0.35), 1.0)
		_fire_light = FX.glow(self, Vector3(0.0, 0.06, 0.2), Color(1.0, 0.5, 0.2), 2.2, 0.5)
		_fire_sound = Sfx.loop(self, "fire", -16.0)
	stopped_engine.emit()


func _update_wreck(delta: float) -> void:
	if _burn_left <= 0.0:
		return
	_burn_left -= delta
	var strength: float = clampf(_burn_left / WRECK_BURN_TIME, 0.0, 1.0)
	if _fire_light != null:
		# Flickering firelight.
		var flicker: float = (0.15 + strength * 0.4) * randf_range(0.7, 1.3)
		(_fire_light.material_override as StandardMaterial3D).albedo_color.a = flicker
	# Ammunition cooking off now and then while it burns.
	if randf() < delta * 0.6 * strength:
		FX.impact(get_parent(), global_position + Vector3(randf_range(-0.4, 0.4), 0.8, randf_range(-0.4, 0.4)), "metal")
	if _burn_left <= 0.0:
		FX.stop_fire(_fire)
		if _fire_sound != null:
			_fire_sound.queue_free()
			_fire_sound = null
		_fire = null
		if _fire_light != null:
			_fire_light.queue_free()
			_fire_light = null


# --- Model ---------------------------------------------------------------
# Built from boxes and cylinders. Sizes are in meters; the hull is about
# 1.6 m long and 1.1 m wide, and its front points toward -Z.

func _build_model() -> void:
	_hull_mat = Shapes.mat(hull_color, 0.2, 0.9, true)
	_turret_mat = Shapes.mat(turret_color, 0.2, 0.9, true)
	_trim_mat = Shapes.mat(hull_color.darkened(0.3), 0.2, 0.9, true)
	var trim: StandardMaterial3D = _trim_mat
	var rubber := Shapes.mat(Color(0.1, 0.1, 0.1))
	var steel := Shapes.mat(Color(0.32, 0.32, 0.33), 0.55)
	var link_mat := Shapes.mat(Color(0.24, 0.23, 0.22), 0.4)
	var black := Shapes.mat(Color(0.04, 0.04, 0.05))
	var glass := Shapes.mat(Color(0.95, 0.9, 0.6))
	glass.emission_enabled = true
	glass.emission = Color(1.0, 0.9, 0.55)
	glass.emission_energy_multiplier = 0.6
	var canvas := Shapes.mat(Color(0.4, 0.36, 0.26))
	var drum := Shapes.mat(Color(0.24, 0.27, 0.2))
	_mats = {"trim": trim, "steel": steel, "black": black, "glass": glass, "canvas": canvas}

	# Tracks stay on the ground; the hull and turret sit on a sprung body
	# that rocks when the tank speeds up, brakes or fires.
	_body = Node3D.new()
	add_child(_body)
	_build_tracks(rubber, steel, link_mat)
	_build_hull(trim, steel, black, glass, canvas, drum, link_mat)
	_build_turret()


func _build_tracks(rubber: Material, steel: Material, link_mat: Material) -> void:
	for side: float in [-1.0, 1.0]:
		var x: float = side * 0.42
		var wheel_turn := Vector3(0.0, 0.0, PI * 0.5)  # wheel axle along X
		# Track run, plus the drive sprocket (front) and idler (rear) as round ends.
		Shapes.box(self, Vector3(0.26, 0.38, 1.2), Vector3(x, 0.21, 0.0), rubber)
		Shapes.cylinder(self, 0.19, 0.19, 0.26, Vector3(x, 0.21, -0.6), rubber, wheel_turn)
		Shapes.cylinder(self, 0.19, 0.19, 0.26, Vector3(x, 0.21, 0.6), rubber, wheel_turn)
		Shapes.cylinder(self, 0.09, 0.09, 0.28, Vector3(x, 0.21, -0.6), steel, wheel_turn)
		Shapes.cylinder(self, 0.08, 0.08, 0.28, Vector3(x, 0.21, 0.6), steel, wheel_turn)
		# Road wheels peeking out of the outer side.
		for i: int in 5:
			var z: float = -0.44 + 0.22 * float(i)
			Shapes.cylinder(self, 0.12, 0.12, 0.05, Vector3(x + side * 0.14, 0.15, z), steel, wheel_turn)
			Shapes.cylinder(self, 0.05, 0.05, 0.06, Vector3(x + side * 0.15, 0.15, z), rubber, wheel_turn)
		# Tread links on top, which slide as the tank drives.
		for i: int in TREADS_PER_TRACK:
			_treads.append(Shapes.box(self, Vector3(0.27, 0.035, 0.06), Vector3(x, 0.41, 0.0), link_mat))


func _build_hull(trim: Material, steel: Material, black: Material, glass: Material,
		canvas: Material, drum: Material, link_mat: Material) -> void:
	# Lower and upper hull. The deck sits between the tracks so they stay visible.
	Shapes.box(_body, Vector3(0.58, 0.32, 1.46), Vector3(0.0, 0.3, 0.0), _hull_mat)
	Shapes.box(_body, Vector3(0.62, 0.1, 1.1), Vector3(0.0, 0.5, 0.06), _hull_mat)
	# Sloped front armor (glacis) and rear plate.
	Shapes.box(_body, Vector3(0.62, 0.06, 0.4), Vector3(0.0, 0.43, -0.64), _hull_mat, Vector3(-0.45, 0.0, 0.0))
	Shapes.box(_body, Vector3(0.62, 0.22, 0.05), Vector3(0.0, 0.42, 0.66), trim)
	# Fenders over the front and rear of the tracks.
	for side: float in [-1.0, 1.0]:
		var x: float = side * 0.42
		Shapes.box(_body, Vector3(0.3, 0.025, 0.2), Vector3(x, 0.45, -0.72), trim)
		Shapes.box(_body, Vector3(0.3, 0.025, 0.14), Vector3(x, 0.45, 0.74), trim)
		# Headlight with a guard.
		Shapes.cylinder(_body, 0.04, 0.045, 0.06, Vector3(side * 0.28, 0.5, -0.8), glass, Vector3(PI * 0.5, 0.0, 0.0))
		Shapes.box(_body, Vector3(0.1, 0.02, 0.03), Vector3(side * 0.28, 0.55, -0.82), steel)
		# Tow hooks and exhaust pipes.
		Shapes.box(_body, Vector3(0.05, 0.05, 0.08), Vector3(side * 0.18, 0.3, -0.78), steel)
		Shapes.cylinder(_body, 0.035, 0.035, 0.12, Vector3(side * 0.18, 0.45, 0.72), black, Vector3(PI * 0.5, 0.0, 0.0))
	# Spare track links bolted to the glacis.
	for i: int in 3:
		Shapes.box(_body, Vector3(0.14, 0.03, 0.07), Vector3(-0.16 + 0.16 * float(i), 0.47, -0.62), link_mat, Vector3(-0.45, 0.0, 0.0))
	# Driver's hatch and periscope.
	Shapes.cylinder(_body, 0.07, 0.07, 0.03, Vector3(-0.14, 0.56, -0.42), trim)
	Shapes.box(_body, Vector3(0.08, 0.03, 0.03), Vector3(-0.14, 0.57, -0.5), black)
	# Engine deck: two grilles with slats.
	for side: float in [-1.0, 1.0]:
		Shapes.box(_body, Vector3(0.24, 0.02, 0.24), Vector3(side * 0.15, 0.56, 0.48), black)
		for i: int in 4:
			Shapes.box(_body, Vector3(0.22, 0.025, 0.02), Vector3(side * 0.15, 0.57, 0.39 + 0.06 * float(i)), steel)
	# Fuel drums strapped across the back.
	for side: float in [-1.0, 1.0]:
		Shapes.cylinder(_body, 0.08, 0.08, 0.28, Vector3(side * 0.16, 0.6, 0.72), drum, Vector3(0.0, 0.0, PI * 0.5))
	# Toolbox and a shovel on the left, stowage on the right.
	Shapes.box(_body, Vector3(0.1, 0.07, 0.3), Vector3(-0.26, 0.58, -0.18), trim)
	Shapes.box(_body, Vector3(0.03, 0.02, 0.32), Vector3(0.27, 0.57, -0.2), steel)
	Shapes.box(_body, Vector3(0.07, 0.02, 0.09), Vector3(0.27, 0.57, -0.4), steel)
	Shapes.box(_body, Vector3(0.1, 0.08, 0.24), Vector3(0.26, 0.59, 0.18), canvas)


func _build_turret() -> void:
	var trim: Material = _mats["trim"]
	var steel: Material = _mats["steel"]
	var black: Material = _mats["black"]
	var glass: Material = _mats["glass"]
	var canvas: Material = _mats["canvas"]
	_turret = Node3D.new()
	_turret.position = Vector3(0.0, 0.56, 0.06)
	_turret.scale = Vector3.ONE * weapon.turret_scale
	_turret.rotation.y = turret_yaw - rotation.y
	_body.add_child(_turret)
	# Turret ring and main body, with angled cheek armor at the front.
	Shapes.cylinder(_turret, 0.36, 0.38, 0.05, Vector3(0.0, 0.0, 0.0), trim)
	Shapes.box(_turret, Vector3(0.62, 0.22, 0.56), Vector3(0.0, 0.12, 0.02), _turret_mat)
	for side: float in [-1.0, 1.0]:
		Shapes.box(_turret, Vector3(0.24, 0.2, 0.3), Vector3(side * 0.2, 0.11, -0.28), _turret_mat, Vector3(0.0, side * 0.45, 0.0))
	Shapes.box(_turret, Vector3(0.56, 0.03, 0.5), Vector3(0.0, 0.245, 0.02), _turret_mat)
	# Rear bustle with a stowage basket full of gear.
	Shapes.box(_turret, Vector3(0.5, 0.17, 0.2), Vector3(0.0, 0.12, 0.38), _turret_mat)
	Shapes.box(_turret, Vector3(0.58, 0.02, 0.18), Vector3(0.0, 0.2, 0.56), steel)
	for side: float in [-1.0, 1.0]:
		Shapes.box(_turret, Vector3(0.02, 0.1, 0.2), Vector3(side * 0.29, 0.25, 0.56), steel)
	Shapes.box(_turret, Vector3(0.56, 0.02, 0.02), Vector3(0.0, 0.3, 0.65), steel)
	Shapes.box(_turret, Vector3(0.22, 0.08, 0.14), Vector3(-0.14, 0.25, 0.55), canvas)
	Shapes.box(_turret, Vector3(0.18, 0.1, 0.13), Vector3(0.12, 0.26, 0.56), canvas)
	# Commander's cupola with vision blocks and a hatch.
	var cupola := Vector3(0.15, 0.29, 0.12)
	Shapes.cylinder(_turret, 0.11, 0.12, 0.09, cupola, _turret_mat)
	for i: int in 6:
		var a: float = TAU * float(i) / 6.0
		Shapes.box(_turret, Vector3(0.04, 0.03, 0.03), cupola + Vector3(sin(a) * 0.11, 0.02, cos(a) * 0.11), black, Vector3(0.0, a, 0.0))
	Shapes.cylinder(_turret, 0.09, 0.09, 0.025, cupola + Vector3(0.0, 0.055, 0.0), trim)
	# Loader's hatch with a roof machine gun.
	Shapes.box(_turret, Vector3(0.16, 0.025, 0.16), Vector3(-0.15, 0.27, 0.1), trim)
	Shapes.box(_turret, Vector3(0.05, 0.08, 0.05), Vector3(-0.15, 0.31, -0.04), steel)
	Shapes.cylinder(_turret, 0.015, 0.015, 0.34, Vector3(-0.15, 0.35, -0.16), black, Vector3(PI * 0.5, 0.0, 0.0))
	Shapes.box(_turret, Vector3(0.05, 0.05, 0.12), Vector3(-0.15, 0.35, -0.02), black)
	# Gunner's sight.
	Shapes.box(_turret, Vector3(0.1, 0.07, 0.1), Vector3(0.18, 0.28, -0.14), _turret_mat)
	Shapes.box(_turret, Vector3(0.08, 0.04, 0.01), Vector3(0.18, 0.29, -0.195), glass)
	# Smoke grenade launchers on both cheeks.
	for side: float in [-1.0, 1.0]:
		for i: int in 3:
			var at := Vector3(side * (0.27 + 0.04 * float(i)), 0.2, -0.12 - 0.05 * float(i))
			Shapes.cylinder(_turret, 0.025, 0.025, 0.1, at, black, Vector3(PI * 0.4, 0.0, -side * 0.6))
	# Two whip antennas at the back.
	for side: float in [-1.0, 1.0]:
		Shapes.cylinder(_turret, 0.025, 0.03, 0.04, Vector3(side * 0.22, 0.26, 0.4), steel)
		Shapes.cylinder(_turret, 0.006, 0.01, 0.6, Vector3(side * 0.22, 0.57, 0.4), black)
	# Gun mantlet, then the barrel (its own node so it can recoil).
	Shapes.box(_turret, Vector3(0.26, 0.17, 0.12), Vector3(0.0, 0.12, -0.38), _turret_mat)
	_barrel = Node3D.new()
	_barrel.position = Vector3(0.0, 0.12, BARREL_REST_Z)
	_turret.add_child(_barrel)
	var along := Vector3(PI * 0.5, 0.0, 0.0)  # cylinder laid along Z
	var length: float = weapon.barrel_length / weapon.turret_scale
	var r: float = weapon.barrel_radius / weapon.turret_scale
	Shapes.cylinder(_barrel, r * 0.9, r * 1.1, length, Vector3(0.0, 0.0, -length * 0.5), _turret_mat, along)
	if weapon.barrel_radius >= 0.04:
		# Fume extractor bulge and a muzzle brake.
		Shapes.cylinder(_barrel, r * 1.5, r * 1.5, length * 0.2, Vector3(0.0, 0.0, -length * 0.5), _turret_mat, along)
		Shapes.cylinder(_barrel, r * 1.2, r * 1.2, 0.03, Vector3(0.0, 0.0, -0.2), trim, along)
		Shapes.box(_barrel, Vector3(r * 3.0, r * 2.0, 0.15), Vector3(0.0, 0.0, -length - 0.04), trim)
		for side: float in [-1.0, 1.0]:
			Shapes.box(_barrel, Vector3(0.01, r * 1.2, 0.04), Vector3(side * r * 1.52, 0.0, -length - 0.04), black)
	else:
		# Autocannon: slim barrel with a flash hider, and an ammo box on the side.
		Shapes.cylinder(_barrel, r * 1.6, r * 1.6, 0.12, Vector3(0.0, 0.0, -length - 0.02), black, along)
		Shapes.box(_turret, Vector3(0.12, 0.12, 0.22), Vector3(0.22, 0.12, -0.3), trim)
	_muzzle_distance = 0.06 + (-BARREL_REST_Z + length + 0.06) * weapon.turret_scale


## Swaps the turret for another weapon (rebuilds the turret model).
func set_weapon(w: Weapon) -> void:
	weapon = w
	turret_turn_speed = w.turret_turn_speed
	if _turret != null:
		_turret.free()
		_build_turret()


func _update_treads() -> void:
	var count: int = TREADS_PER_TRACK
	for i: int in _treads.size():
		var slot: int = i % count
		var z: float = -TREAD_RUN * 0.5 + TREAD_SPACING * float(slot) + _track_offset
		# Moving forward means the top of the track slides backward (+Z).
		_treads[i].position.z = -z
	var dt: float = get_physics_process_delta_time()
	_recoil = move_toward(_recoil, 0.0, dt * 0.9)
	_barrel.position.z = BARREL_REST_Z + _recoil
	# Suspension: a damped spring pulls the body back level.
	_sway_vel += (-_sway * SWAY_STIFFNESS - _sway_vel * SWAY_DAMPING) * dt
	_sway += _sway_vel * dt
	_body.rotation = Vector3(_sway.x, 0.0, _sway.y)
