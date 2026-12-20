# EARTHFORGE — World Simulation Milestone

## Implemented source foundations (runtime unverified)
- Worker-thread deterministic terrain surface data generation.
- Four distance-selected terrain resolutions and vertical edge skirts.
- Shared boundary heights use the same world-space deterministic height function.
- Main-thread terrain mesh and collision creation.
- Queued water/prop assembly and cave extraction callbacks.
- Signed underground density field with deterministic tunnel corridor and editable spherical carve operations.
- Marching-tetrahedra cave surface extraction with collision generation.
- Prototype surface excavation now records sparse radial height deltas, asynchronously regenerates the affected terrain surface data, rebuilds its collision on the main thread and persists the terrain category. Underground cave carving remains available as a separate API.
- Versioned region delta storage loads/saves cave-cell edits during region lifecycle. Dirty writes hydrate the existing payload and preserve unrelated terrain/structure/cave categories; incompatible versions and coordinate mismatches are rejected.
- LOW/BALANCED/HIGH quality profiles adjust shadows, active region radius and assembly budget.
- Smoke-test script covers terrain data sizes, shared-edge height agreement, LOD selection, cave carving and cave mesh creation.

## Remaining work
1. Replace skirts with neighbour-aware LOD transition stitching and LOD morphing.
2. Add independent lower-resolution collision and surface deformation/rebuild.
3. Split cave extraction into worker-generated geometry data plus budgeted main-thread mesh/collision creation.
4. Add volumetric surface-to-cave excavation, mining tools, structure placement and full terrain/structure persistence.
5. Expand robust save/load tests and schema migration; a regression now covers preserving cave data when a later structure-category write is saved.
6. Thermal-aware quality adaptation, region pooling and measured device profiling.
7. Run the headless smoke test and Godot Android Editor import/runtime validation.

## Performance policy
- No per-frame world regeneration.
- No per-tree independent physics body.
- Use MultiMesh/merged geometry for repeated vegetation.
- Keep worker threads to pure data computation; create Godot scene and rendering resources on main thread.
- Keep main-thread assembly incremental; one expensive callback can still exceed its budget.
- Target 60 FPS, report measured frame-time percentiles and thermal behaviour.

## Current truth
The cave system now has a visible mesh extraction path and generated collision, and the prototype DIG action updates its density field. Cave meshing is a coarse 4 m marching-tetrahedra pass, still executed as one main-thread callback. The surface above the cave is not excavated. LOD skirts reduce visible cracks but are not a substitute for neighbour-aware transition stitching. Only cave edits are currently connected to region persistence. Quality adaptation is FPS-based rather than thermal-aware. The smoke-test script has been added but has not been run because no Godot command-line runtime is available in this workflow. No successful Godot import, runtime or phone benchmark is claimed.
