# EARTHFORGE — World Simulation Milestone

## Objective
Move from a static showcase to a coherent, expandable survival-world foundation. This milestone is considered complete only when the world can move through regions, retain player-made changes, and expose environmental pressure to survival gameplay.

## Implemented slice (source committed; runtime unverified)
- Integer region coordinates and deterministic generation from world seed + region coordinate.
- Camera-centred active region window with configurable region size/radius and distant-region unloading.
- One background worker computes deterministic terrain vertex, normal, color, UV, and index arrays.
- Main thread creates ArrayMesh, collision shapes, water, foliage, and rocks from the worker result.
- Obsolete worker results are discarded if the player moves outside the requested active region radius.
- Repeated foliage and rocks rendered through MultiMesh instancing.
- Valley river ribbon generated across relevant region tiles.
- Main scene uses the region streamer rather than the former single finite terrain/forest build.
- Player spawn height function matches the streamed terrain height function.
- FPS-sampled quality governor with hysteresis currently controls shadow quality.

## Remaining milestone requirements
1. Multi-resolution surface LOD, seam handling, and distance-based detail.
2. Further main-thread budgeting or pooling for mesh upload, collision, water, and prop creation.
3. Underground 3D density field with cave connectivity and editable deltas.
4. Save/load of terrain and structure deltas across app restarts, wired into region lifecycle.
5. Survival simulation connected to real biome/weather exposure and shelter.
6. Thermal-aware update budgets and a repeatable performance overlay.
7. Headless Godot parse/import validation and on-device profiling.

## Non-negotiable performance policy
- No per-frame world regeneration.
- No per-tree independent physics body.
- Use MultiMesh or merged static geometry for repeated vegetation/rocks.
- Keep collision meshes lower detail than render meshes.
- Generate chunks incrementally with a strict per-frame work budget.
- Pool chunk resources; avoid allocation spikes during traversal.
- Reduce shadow distance, foliage density, and render scale under thermal or frame-time pressure.
- Target 60 FPS; report measured frame-time percentiles on the Moto G96 rather than claiming success from desktop estimates.

## Survival design principles
- Harshness must be legible: environmental danger has cues, causes and counterplay.
- Food and water differ in quality and risk; untreated water is not equivalent to safe water.
- Shelter, clothing, fire, rest and planning must matter.
- Failure creates consequences but must not feel arbitrary.
- Creative mode is separate and does not inherit survival depletion.

## Current truth
The streaming path now calculates surface data on one worker thread. Scene-tree nodes, mesh resources, collision shapes, water, and props are still built on the main thread. The worker is bounded to one active job and results outside the current active radius are discarded. This reduces terrain-sampling work on the main thread but does not eliminate region-assembly spikes. The standalone survival model and persistence class are not yet integrated into this runtime path. There is no LOD or underground volumetric terrain yet. The project has not been parsed or run in Godot during this workflow, and no device performance result is claimed.
