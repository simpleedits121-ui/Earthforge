# EARTHFORGE

Android-first procedural open-world survival game development project.

## Playable prototype: World Slice 0.1

A first Godot 4.x mobile prototype is now in the repository:
- `project.godot` — mobile renderer and project configuration.
- `scenes/main.tscn` — world entry scene.
- `scripts/world.gd` — procedural terrain, forest, rocks, river ribbon, first-person movement, touch look, virtual movement input, day/night cycle, and basic survival meters.

### Open on Android
1. Install/open Godot 4.7.2 Android Editor.
2. Import this repository as a local Godot project (clone/download the repository first).
3. Open `project.godot` and run the main scene.
4. Left-side touch drag moves; right-side drag looks; on-screen buttons jump, forage, and drink. Keyboard WASD/arrows and Space are also mapped.

### Prototype status and honest limitations
This is a playable foundation, not the complete EARTHFORGE world. The terrain is a generated heightfield; the river is a visual ribbon; forage is a prototype action; the water interaction is deliberately simple. There is not yet persistent world streaming, true volumetric caves/digging, inventory/crafting, wildlife AI, weather simulation, save/load, or engineered building. The survival meters are early gameplay scaffolding, not a balanced survival system.

## Long-term direction
- Large continuous streamed world with persistent region changes.
- Hybrid terrain: heightfield surface plus 3D density/SDF underground.
- Survival and separate creative modes.
- Rich biomes, climate, water, vegetation, wildlife, structures, and engineering.
- Mobile-first performance, with 60 FPS as a measured target rather than a guarantee.

## Technology policy
Godot is the current visual/playable prototype environment. Rust is reserved for future performance-critical native systems where profiling proves it is useful. No Dust-language dependency is introduced: the name refers to multiple unrelated projects, and none is currently a safer foundation than the established toolchain.

## Development constraints
Android-first, free tooling, no required PC or paid cloud compute. Validate performance on the target phone before increasing world density or visual complexity.
