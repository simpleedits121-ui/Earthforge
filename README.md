# EARTHFORGE

Android-first procedural open-world survival game development project.

## World Slice 0.5 — streaming and underground foundations

The Godot project includes:
- Deterministic terrain surface data generated on one worker thread.
- Four distance-selected terrain grid levels (48, 24, 12, 6) with vertical edge skirts to reduce visible LOD cracks.
- Main-thread terrain mesh and collision creation, with water and vegetation moved into a queued secondary assembly step.
- A frame-budget queue that limits secondary assembly to one step per frame and tracks its execution time.
- A deterministic underground signed-density field with a connected tunnel corridor and editable spherical carve operations.
- Versioned region delta storage for terrain, structures and cave-cell changes; cave deltas are loaded and saved as regions stream.
- Adaptive LOW/BALANCED/HIGH settings that adjust shadow distance, active region radius and assembly budget.
- Existing first-person movement, touch controls, survival HUD, day/night lighting and FPS quality governor.

## Important implementation boundaries

This is a substantial foundation, not a completed voxel-cave system:
- LOD currently selects grid resolution per region and adds edge skirts. It does not yet implement neighbour-aware transition stitching or continuous LOD morphing. Collision currently uses the same surface mesh as rendering.
- The assembly queue budgets secondary water/prop creation as a single step; it does not yet split mesh upload or collision cooking into smaller slices. A single expensive step can still exceed its time budget.
- The density field and carve/persistence APIs are implemented, but there is not yet a marching-cubes/tetrahedra extractor, visible underground cave mesh, mining tool, or terrain-edit visual rebuild.
- Region delta storage supports terrain/structure/cave categories, but terrain and structure editing gameplay is not yet wired to it.
- The performance governor is FPS-based, not thermal-aware. Quality settings are conservative presets, not a measured hardware calibration.

## Open on Android
1. Install/open Godot 4.7.2 Android Editor.
2. Clone/download this repository and import it as a Godot project.
3. Open `project.godot` and run the main scene.
4. Left-side touch drag moves; right-side drag looks; on-screen buttons jump, forage and drink.

## Validation status

Source changes are committed, but a Godot parser/import run and Moto G96 device test have not yet been performed. The 60 FPS target is not claimed as achieved. Validate parser output, region boundaries, collision and thread lifecycle before treating this slice as runtime-ready.

## Long-term direction
- Large continuous streamed world with persistent region changes.
- Hybrid heightfield surface plus 3D density/SDF underground.
- Survival and separate creative modes.
- Rich biomes, climate, water, vegetation, wildlife, structures and engineering.
- Android-first, free tooling and measured mobile performance.
