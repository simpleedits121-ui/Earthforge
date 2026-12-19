# EARTHFORGE — World Simulation Milestone

## Objective
Move from a static showcase to a coherent, expandable survival-world foundation. This milestone is considered complete only when the world can move through regions, retain player-made changes, and expose environmental pressure to survival gameplay.

## System boundaries
- **World coordinates:** integer region coordinates; region size is configurable. World generation must be deterministic from world seed + region coordinate.
- **Streaming:** maintain an active region window around the camera/player; unload distant region nodes. Region generation must be budgeted and moved off the frame-critical path before density grows.
- **Persistence:** save only region deltas (mined voxels, placed blocks, harvested resources, structures, and simulation changes). Regenerate untouched base terrain from seed.
- **Survival:** simulation consumes ambient temperature, wetness, shelter, and exertion. UI reads snapshots; it must not own gameplay rules.
- **Rendering:** surface terrain and underground density are separate representations. Surface LOD and volumetric LOD must be independent.
- **Simulation:** wildlife, vegetation, water and weather use coarse simulation outside active regions, detailed simulation near the player.

## Required next integrated slice
1. Deterministic region identity and streaming around the player.
2. Surface generation with multi-resolution LOD and no visible region seams.
3. Underground density field with cave connectivity and editable deltas.
4. Save/load of terrain and structure deltas across app restarts.
5. Survival simulation connected to real biome/weather exposure.
6. Mobile quality tiers, thermal-aware update budgets, and a repeatable performance overlay.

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
The existing first-person prototype remains the visual entry point. The newly added streamer, survival model and persistence classes are foundations; they are not yet wired into the main scene or validated in the Godot runtime. The next integration pass must connect them and add automated headless validation before claiming the milestone is playable.
