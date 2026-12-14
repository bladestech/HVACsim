# HVACsim

A realistic 3D HVAC and refrigeration career game built in Godot 4. Start as an apprentice running service calls, earn your certifications, open your own shop, and grow it into an equipment manufacturer and then a group of companies.

Early development. See [docs/PLAN.md](docs/PLAN.md) for the roadmap.

## Requirements
- [Godot 4.8](https://godotengine.org/) (standard build, no .NET needed)
- [Node.js](https://nodejs.org/) 20 or newer, only for rebuilding 3D models

## Getting started
```sh
npm install        # installs the sculta model compiler
npm run models     # builds art_src/models/*.sculta -> assets/models/*.glb
godot --path .     # or open project.godot in the Godot editor
```

The game opens at the shop:
- **Ride-along week:** your first three calls are with Ray, your mentor on the radio.
- **Dispatch board:** after that, a new set of generated calls every day, cooling in summer and heating in winter, on gas furnaces, heat pumps and AC.
- **Certification:** take the EPA 608-style practice exam.
- **Supply house:** buy recovery and vacuum gear so you can do refrigerant work yourself instead of calling Ray.

## Controls
| Key | Action |
|---|---|
| WASD, Shift, Ctrl | Move, sprint, crouch |
| 1-7 / mouse wheel | Hands, multimeter, clamp meter, gauges, air thermometer, leak detector, screwdriver |
| LMB / RMB | Use the tool on what you aim at (red/black probe, connect/remove) |
| E | Interact (panels, doors, switches, thermostat, filter, parts, van) |
| R | Multimeter mode (V, Ω, µF, µA DC) |
| J | Job tablet: work order, diagnosis, hints, wrap up |
| Tab | Tech notebook |
| Esc | Pause |

## Tests
```sh
godot --headless --path . -s tests/run_tests.gd        # simulation checks
godot --headless --path . res://tests/playtest.tscn    # bot plays every job end to end
```

To check visuals without a window popping up or grabbing the mouse, use the screenshot helper. The window opens off-screen and the game quits after saving:
```powershell
tools/shot.ps1 out.png res://scenes/world/job_site.tscn --cam=4,-21,1.7,20,2 --tool=3
```
Shot mode never writes your save. Options:
- `--cam=x,y,z,yaw,pitch`: camera position in house coordinates (meters).
- `--tool=N`: the 0-based hotbar slot.
- `--job=<template>`: load a generated call, for example `heat_flame_sensor`.
- `--act=<hotspot>`: trigger an action before the shot, for example `furn.burner_door`.
- `--sim=<seconds>`: run the system forward before the shot.
- `--career` and `--tab=calls|shop|cert`: show the dispatch screens with a mid-career profile.

The dev sandbox (`scenes/dev/sandbox.tscn`) shows the generated models under realistic lighting. Right-drag orbits the camera and the mouse wheel zooms.

## Project layout
| Path | Contents |
|---|---|
| `art_src/models/` | Model source scripts ([sculta](https://github.com/wrong-nebula/sculta)) |
| `assets/` | Generated models, textures, audio |
| `scripts/sim/` | Refrigeration and electrical simulation (no visuals) |
| `scripts/` | Player, interaction, tools, jobs, autoloads |
| `data/` | Jobs, fault templates (`data/jobs/templates`), notebook and exam bank |
| `scenes/` | World, equipment, UI and dev scenes |
| `tools/` | Build scripts |

## License
Apache License 2.0. See [LICENSE](LICENSE). All brands in the game are fictional.
