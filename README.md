# EARTHFORGE

Android-first procedural open-world survival game development project.

## Playable prototype: World Slice 0.2

The Godot project now boots into a deterministic region-streaming surface prototype:
- `project.godot` and `scenes/main.tscn` — mobile-renderer project and entry scene.
- `scripts/world.gd` — first-person controller, touch look/movement, survival HUD, day/night lighting.
- `scripts/world_streamer.gd` — camera-centred region window, unload distance, and configurable per-frame generation budget.
- `scripts/terrain_region.gd` — seeded terrain tiles, per-tile collision, valley river ribbon, and deterministic foliage/rocks using MultiMesh instancing.

Region size is 64 metres by default. A 3×3 active window is requested around the player; one new region is generated per frame by default. Terrain is generated from the world seed and integer region coordinates, so revisiting a coordinate reproduces its base terrain and prop placement.

## Open on Android
1. Install/open Godot 4.7.2 Android Editor.
2. Clone/download this repository to local storage and import it as a Godot project.
3. Open `project.godot` and run the main scene.
4. Left-side touch drag moves; right-side drag looks; on-screen buttons jump, forage, and drink. Keyboard WASD/arrows and Space are mapped.

## Engineering status and limitations

**Implemented in source:** deterministic surface-region generation, camera-centred region activation/unloading, incremental region creation budget, per-region collision, MultiMesh foliage/rocks, continuous valley water ribbon, and player spawn height matched to the terrain function.

**Not yet implemented:** multi-resolution LOD, seam stitching across differing LODs, asynchronous worker-thread generation, region pooling, persistent terrain/structure edits wired into the streamer, true 3D density/SDF caves and digging, inventory/crafting, wildlife AI, climate/weather simulation, and a balanced survival model connected to the environment.

The current region mesh and collision are generated synchronously when a region enters the budget. This is an early streaming foundation, not yet a production-ready infinite-world pipeline. The 60 FPS target must be verified on the Moto G96 with frame-time and thermal measurements; it is not claimed as achieved. Godot runtime parsing and on-device testing have not yet been performed in this workflow.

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
