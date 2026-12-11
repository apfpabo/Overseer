# Tank Arena

A small top-down tank game for **Godot 4.7**. It is a separate project from CUSTODIAN:
open this `tank_game` folder on its own in Godot.

## Controls

| Key | Action |
|---|---|
| W / S (or ↑ / ↓) | Drive forward / back |
| A / D (or ← / →) | Turn the tank |
| Mouse | Aim the turret |
| Left click or Space | Fire |
| 1 / 2 / 3 | Pick a turret (before each battle) |
| M | Mute / unmute sound |
| R | Restart |
| Esc | Quit |

## How it plays

Pick a turret, then survive waves of enemy tanks on a desert battlefield full
of bombed-out buildings. Red arrows at the screen edge point to enemies you can't see.

**Turrets** (data files in `data/weapons/`, editable in Godot's Inspector):
- **105mm Cannon**: all-rounder.
- **152mm Heavy Gun**: huge shells with a blast that hurts everything nearby; slow reload and turret.
- **30mm Autocannon**: rapid fire, low damage per round, fast turret; best against sides and rears.

**Enemies**: medium tanks (105mm) from wave 1, then light tanks (autocannon bursts)
and heavy tanks (152mm, thick armor). Their aim wobbles and they take a moment to react.

**Armor and ricochets**: front armor takes 0.6x damage, sides 1x, rear 1.6x. Shells
that strike a plate at a flat angle can glance off ("RICOCHET"; repeated hits stack, e.g. "SIDE HIT x3"): angle your front
toward the enemy and go for their sides and rear. Small rounds bounce more, heavy shells rarely.

**Repairs**: repair kits (green crates) appear on the map and are dropped by destroyed
enemies; drive over one for +10 armor. When you haven't been hit for 6 seconds, the crew
patches the tank up to 60%. Clearing a wave repairs 4 armor.

**Handling**: tanks are heavy: they speed up and brake gradually, rock on their
suspension, and get shoved back by recoil.

- Ruined walls, barriers, wrecked cars and burnt-out tanks block tanks and shells.
- Structures can be destroyed: walls crumble into rubble you can drive over, cars
  crumple, fuel drums explode (and hurt nearby tanks), palms and poles topple,
  sandbags burst. Driving into crates, sandbags, palms, poles or drums flattens them.
- Destroyed tanks stay on the map as burning wrecks you can use as cover.
- Enemies find their way around obstacles (pathfinding on a half-meter grid).

## Sound

Sound effects are synthesized in code (`scripts/sfx.gd`), layered like real recordings:
a sharp crack, a deep thump and a rumbling tail with a desert echo for the guns; clanks,
ricochet whines, crunching concrete, dirt impacts, a diesel engine, crackling fire and
radio beeps. They are generated on the first run (a second or two) and saved to the
user folder, so later starts are instant. A light reverb and limiter sit on the mix, and
distant sounds are muffled. Press M to mute. Bass-heavy: best on headphones or speakers.

## Look

"3D pixel art": real 3D models (built from boxes and cylinders in code, no model or
image files) rendered at 640x360 and scaled up with sharp pixels, with dark outlines,
a limited dithered color palette, grimy textures, a warm low sun with bluish
shadows, light sand haze and blowing sand. Particle effects for muzzle blasts,
tracers, impacts (sparks, chips, dust), explosions (fireball, debris, shockwave,
smoke column) and burning wrecks. The camera looks straight down and
follows your tank.
