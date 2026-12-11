class_name RepairKit
extends Area3D
## A repair kit lying on the ground: a green crate with a white cross. Drive
## over it to restore armor. Enemies drop them; more appear over time.

const HEAL: int = 10
const LIFETIME: float = 45.0

var _age: float = 0.0
var _model: Node3D
var _ring_mat: StandardMaterial3D


static func spawn(parent: Node, at: Vector3) -> RepairKit:
	var kit := RepairKit.new()
	kit.position = Vector3(at.x, 0.0, at.z)
	parent.add_child(kit)
	return kit


func _ready() -> void:
	add_to_group("repair_kits")
	collision_layer = 0
	collision_mask = 2  # only the player picks it up
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 1.0, 1.0)
	shape.shape = box
	shape.position.y = 0.5
	add_child(shape)
	body_entered.connect(_on_body_entered)
	_model = Node3D.new()
	add_child(_model)
	var green := Shapes.mat(Color(0.22, 0.36, 0.2))
	var white := Shapes.mat(Color(0.92, 0.9, 0.85))
	Shapes.box(_model, Vector3(0.6, 0.35, 0.45), Vector3(0.0, 0.2, 0.0), green)
	Shapes.box(_model, Vector3(0.36, 0.02, 0.1), Vector3(0.0, 0.385, 0.0), white)
	Shapes.box(_model, Vector3(0.1, 0.02, 0.3), Vector3(0.0, 0.385, 0.0), white)
	Shapes.box(_model, Vector3(0.62, 0.05, 0.08), Vector3(0.0, 0.3, 0.0), Shapes.mat(Color(0.15, 0.15, 0.14)))
	# A pulsing ring on the ground so it is easy to spot.
	var ring := FX.glow(self, Vector3(0.0, 0.05, 0.0), Color(0.5, 1.0, 0.5), 0.9, 0.35)
	_ring_mat = ring.material_override


func _process(delta: float) -> void:
	_age += delta
	_model.rotation.y += delta * 1.2
	_model.position.y = 0.06 + sin(_age * 3.0) * 0.05
	_ring_mat.albedo_color.a = 0.2 + 0.2 * (0.5 + 0.5 * sin(_age * 4.0))
	if _age > LIFETIME - 5.0:
		visible = fmod(_age, 0.3) < 0.18  # blinks before it disappears
	if _age > LIFETIME:
		queue_free()


func _on_body_entered(body: Node3D) -> void:
	if body is PlayerTank and not (body as PlayerTank).is_wreck:
		var tank: PlayerTank = body
		if tank.health >= tank.max_health:
			return  # already fully repaired: leave it for later
		tank.heal(HEAL)
		Sfx.play(get_parent(), "pickup", global_position, 0.0)
		FX.dust_cloud(get_parent(), global_position + Vector3.UP * 0.3, Color(0.6, 0.9, 0.6), 6, 0.6)
		queue_free()
