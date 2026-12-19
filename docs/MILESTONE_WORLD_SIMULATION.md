# EARTHFORGE — World Simulation Milestone

## Implemented source foundations (runtime unverified)
- Deterministic surface generation on one worker thread.
- Four distance-selected terrain resolutions (48/24/12/6) and vertical edge skirts.
- Main-thread terrain mesh/collision assembly.
- A queued secondary assembly step for water and MultiMesh props, limited to one step per frame.
- Signed underground density sampling with deterministic tunnel corridor and spherical carve edits.
- Versioned region delta storage with cave delta load/save on region activation/unload.
- LOW/BALANCED/HIGH quality profiles wired to shadow distance, region radius and assembly budget.
- FPS governor with hysteresis.

## Remaining work
1. Neighbour-aware LOD transition stitching, LOD morphing and independent lower-resolution collision.
2. Split expensive mesh/collision/prop assembly into smaller time-budgeted tasks; add region pooling.
3. Marching-cubes or marching-tetrahedra density extraction and visible cave/underground chunk meshes.
4. Player mining/building tools that modify density/surface data, rebuild affected chunks, and persist edits.
5. Wire terrain and structure delta categories into gameplay and region rebuild.
6. Thermal-aware quality adaptation, plus repeatable frame-time and thermal profiling.
7. Headless Godot parse/import validation and Moto G96 on-device tests.

## Performance policy
- No per-frame world regeneration.
- No per-tree independent physics body.
- MultiMesh or merged static geometry for repeated vegetation/rocks.
- Separate render and collision resolution where possible.
- Strict per-frame assembly budget; note that a single callback can still exceed the budget.
- Target 60 FPS; report measured frame-time percentiles rather than estimates.

## Survival principles
- Environmental danger has cues, causes and counterplay.
- Food and water differ in quality and risk.
- Shelter, clothing, fire, rest and planning matter.
- Creative mode is separate from survival depletion.

## Current truth
This source milestone adds LOD grid selection and edge skirts, but not neighbour-aware transition meshes. Cave density sampling, carve edits and persistence are implemented as data foundations; cave meshes and mining gameplay are not yet present. Secondary region assembly is queued but water/prop creation remains one indivisible callback. Quality profiles are not thermal-aware. The project has not been parsed or run in Godot during this workflow, and no device performance result is claimed.
