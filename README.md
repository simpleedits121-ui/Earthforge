# EARTHFORGE

Android-first procedural open-world survival game development project.

## Playable prototype: World Slice 0.4

The Godot project boots into a deterministic region-streaming surface prototype:
- `project.godot` and `scenes/main.tscn` — mobile-renderer project and entry scene.
- `scripts/world.gd` — first-person controller, touch look/movement, survival HUD, day/night lighting, and adaptive shadow tier.
- `scripts/world_streamer.gd` — camera-centred region window, unload distance, stale-result rejection, and a single background terrain-data worker.
- `scripts/terrain_region.gd` — seeded terrain tiles, per-tile collision, valley river ribbon, and deterministic foliage/rocks using MultiMesh instancing.
- `scripts/performance_governor.gd` — FPS sampling with hysteresis for shadow-quality changes.

Region size is 64 metres by default. A 3×3 active window is requested around the player. Terrain vertex positions, normals, colors, UVs, and indices are calculated on one worker thread. Godot mesh resources, collision shapes, water, and props are created on the main thread. Only one terrain-data job runs at a time, keeping worker concurrency bounded.

## Open on Android
1. Install/open Godot 4.7.2 Android Editor.
2. Clone/download this repository to local storage and import it as a Godot project.
3. Open `project.godot` and run the main scene.
4. Left-side touch drag moves; right-side drag looks; on-screen buttons jump, forage, and drink. Keyboard WASD/arrows and Space are mapped.

## Engineering status and limitations

**Implemented in source:** deterministic surface-data generation on a worker thread; main-thread region mesh/collision assembly; camera-centred region activation/unloading; stale worker-result rejection; per-region collision; MultiMesh foliage/rocks; continuous valley water ribbon; player spawn height matched to terrain; and an FPS-based shadow-quality governor.

**Still needed:** multi-resolution LOD and seam stitching, asynchronous prop/water/collision preparation or further main-thread budgeting, region pooling, persistent terrain/structure edits wired into the streamer, true 3D density/SDF caves and digging, inventory/crafting, wildlife AI, climate/weather simulation, and a balanced survival model connected to the environment.

The worker moves terrain sampling and array construction off the main thread, but mesh upload, collision creation, water, and prop creation remain on the main thread and can still cause frame spikes. The performance governor currently changes shadow quality only; it is not thermal-aware. The 60 FPS target must be verified on the Moto G96 with frame-time and thermal measurements; it is not claimed as achieved. Godot runtime parsing and on-device testing have not yet been performed in this workflow.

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
