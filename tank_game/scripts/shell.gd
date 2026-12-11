class_name Shell
extends Area3D
## A tank shell. Flies straight, damages the first tank or crate it hits,
## and disappears on walls.

## How far a shell flies before it comes down in the sand (meters).
const RANGE: float = 22.0

var team: String = "player"
var damage: int = 1
## Blast around the impact (heavy gun). Hurts enemy tanks and structures.
var splash_radius: float = 0.0
var splash_damage: int = 0
## Size of the tracer and impact effects (1 = standard shell).
var size: float = 1.0
var velocity: Vector3 = Vector3.ZERO
var _age: float = 0.0
var _speed: float = 16.0
var _done: bool = false
var _ricocheted: bool = false
var _ignore: Node = null  # the tank it just bounced off


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1 | 2 | 4 | 8  # walls/crates, player, enemies, wrecks
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.13
	shape.shape = sphere
	add_child(shape)
	body_entered.connect(_on_body_entered)

	# Tracer: a hot bright core with a glowing streak behind it.
	var color: Color = Color(1.0, 0.85, 0.5) if team == "player" else Color(1.0, 0.5, 0.25)
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(1.0, 1.0, 0.9)
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var core := MeshInstance3D.new()
	var core_mesh := BoxMesh.new()
	core_mesh.size = Vector3(0.09, 0.09, 0.3)
	core.mesh = core_mesh
	core.material_override = core_mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(core)
	for i: int in 3:
		var glow_mat := StandardMaterial3D.new()
		glow_mat.albedo_color = Color(color, 0.55 - 0.15 * float(i))
		glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		var glow_mesh := BoxMesh.new()
		var w: float = 0.16 - 0.04 * float(i)
		glow_mesh.size = Vector3(w, w, 0.5)
		var glow := MeshInstance3D.new()
		glow.mesh = glow_mesh
		glow.material_override = glow_mat
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		glow.position.z = 0.3 + 0.45 * float(i)
		add_child(glow)
	# Glow cast on the ground under the tracer (a fake light, see FX.glow).
	FX.glow(self, Vector3(0.0, 0.06 - Tank.MUZZLE_HEIGHT, 0.0), color, 0.9, 0.35)
	rotation.y = Tank.yaw_of(velocity)
	scale = Vector3.ONE * size
	_speed = velocity.length()


func _physics_process(delta: float) -> void:
	position += velocity * delta
	_age += delta
	if _age > _flight_time():
		# Missed everything: it comes down and slams into the sand.
		_done = true
		var world: Node3D = get_parent() as Node3D
		FX.ground_impact(world, global_position, size)
		Sfx.play(world, "impact_ground", global_position, -4.0 + 3.0 * (size - 1.0), 1.0 / sqrt(size))
		if splash_radius > 0.0:
			FX.explosion(world, global_position, splash_radius * 0.35)
			Damage.splash(world, global_position, splash_radius, splash_damage, splash_damage, null, team)
		queue_free()


func _flight_time() -> float:
	return RANGE * (0.85 if size > 1.2 or size < 0.8 else 1.0) / maxf(_speed, 0.1)


func _on_body_entered(body: Node3D) -> void:
	if _done:
		return
	var kind: String = "sand"
	if body == _ignore:
		return
	if body is Tank:
		var tank: Tank = body
		if tank.team == team:
			return  # no friendly fire
		kind = "metal" if tank.is_wreck else "armor"
		if not tank.is_wreck:
			var hit: Dictionary = tank.take_hit(damage, velocity, global_position, size)
			if hit["ricochet"] and not _ricocheted:
				_bounce(tank, hit["normal"])
				return
			if team == "player" and size >= 0.8:
				# A split-second freeze sells the impact (longer for a kill).
				FX.hitstop(get_tree(), 0.09 if tank.is_wreck else 0.045)
			if team == "player":
				var zone: String = hit["zone"]
				if zone == "rear":
					FX.popup(get_parent(), tank.global_position, "REAR HIT", Color(1.0, 0.55, 0.3), tank.get_instance_id())
				elif zone == "side":
					FX.popup(get_parent(), tank.global_position, "SIDE HIT", Color(1.0, 0.85, 0.5), tank.get_instance_id())
	elif body is Block:
		var block: Block = body
		match block.kind:
			Block.Kind.CRATE:
				kind = "wood"
			Block.Kind.METAL, Block.Kind.EXPLOSIVE:
				kind = "metal"
			Block.Kind.SANDBAG, Block.Kind.TOPPLE:
				kind = "sand"
			_:
				kind = "concrete"
		block.take_damage(damage, global_position - velocity.normalized())
	_done = true
	var world: Node3D = get_parent() as Node3D
	FX.impact(world, global_position, kind, size)
	Sfx.play(world, "hit_" + ("metal" if kind == "armor" else kind), global_position, -2.0 + 3.0 * (size - 1.0), 1.0 / sqrt(size))
	if splash_radius > 0.0:
		# Heavy shell: a real explosion that hurts everything around it.
		FX.explosion(world, global_position, splash_radius * 0.35)
		Sfx.play(world, "explosion", global_position, -2.0)
		Damage.splash(world, global_position, splash_radius, splash_damage, splash_damage, body, team)
	else:
		# The blast still chips nearby structures (sandbags, walls next to the hit).
		Damage.splash(world, global_position, 1.1 * size, 0, 1, body, team)
	queue_free()


## Glances off armor: sparks and a ping, then flies on at a new angle with
## less speed and damage. It can only bounce once.
func _bounce(tank: Tank, normal: Vector3) -> void:
	_ricocheted = true
	_ignore = tank
	var world: Node3D = get_parent() as Node3D
	FX.ricochet(world, global_position, normal)
	Sfx.play(world, "ricochet", global_position, -2.0, 1.0 / sqrt(size))
	if team == "player" or tank.team == "player":
		FX.popup(world, tank.global_position, "RICOCHET", Color(0.75, 0.85, 1.0), tank.get_instance_id())
	velocity = velocity.bounce(normal) * 0.6
	velocity.y = 0.0
	damage = maxi(damage / 2, 1)
	rotation.y = Tank.yaw_of(velocity)
	position += normal * 0.25
	_age = maxf(_age, _flight_time() - 0.35)  # a bounced shell doesn't fly far
