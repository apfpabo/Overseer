class_name Weapon
extends Resource
## A turret and its gun. The three weapons are data files in data/weapons/
## (open them in Godot's Inspector to tweak numbers without touching code).

@export var display_name: String = "Cannon"
@export_multiline var description: String = ""
@export_group("Gun")
## Damage of a direct hit (player tanks have 24 armor).
@export var damage: int = 5
## Seconds between shots.
@export var cooldown: float = 0.7
@export var shell_speed: float = 16.0
## Random aim error, in radians (0.05 is about 3 degrees).
@export var spread: float = 0.0
## Blast around the impact that also hurts tanks and structures (0 = none).
@export var splash_radius: float = 0.0
@export var splash_damage: int = 0
## How hard each shot shoves the tank back (meters per second).
@export var recoil_push: float = 0.6
## Camera shake per shot (player only).
@export var shake: float = 0.18
## Name of the firing sound (see Sfx).
@export var sound: String = "cannon"
@export_group("Turret")
@export var turret_turn_speed: float = 5.0
## Size of the turret and gun model (1 = standard).
@export var turret_scale: float = 1.0
@export var barrel_length: float = 1.02
@export var barrel_radius: float = 0.05
## Size of shells, muzzle flash and impact effects (1 = standard).
@export var shell_scale: float = 1.0
