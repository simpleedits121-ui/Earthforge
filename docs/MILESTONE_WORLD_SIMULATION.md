# EARTHFORGE — World Simulation Milestone

## Implemented source foundations (runtime unverified on device)
- Worker-thread deterministic terrain surface data generation (seeded gradient fBm, masked ridged hills, detail and a smooth shared river valley).
- Four distance-selected terrain resolutions with neighbour level constraints and double-sided vertical edge skirts.
- Shared boundary heights, normals, vertex colours and UVs use the same world-space deterministic height function; collision is built from the ground surface only, never skirts.
- Main-thread atomic terrain surface/collision/skirt replacement; stale collision roots are detached immediately.
- Shared terrain shader blends grass/soil/rock in world space from slope, altitude and noise; water shader follows the river corridor; cave, foliage, rock and bark materials are cached once for the whole streamer.
- Procedural cached prop meshes (tapered root-flared trunks, lumpy foliage lobes, irregular conifer tiers with closed undersides, blended rock boulders, tapered grass blades) drawn through bounded MultiMesh batches with per-instance colour and custom bounds.
- Dynamic world presentation: day/night sky, sun colour/energy, ambient colour/energy, exponential fog and weather (clear/rain/fog) presentation; rain particles are bounded for mobile.
- Hybrid outdoor/underground editable terrain:
  - Outdoors, seeded heightfield tiles own the only ground mesh and matching trimesh collision. Sparse surface excavation edits are stored region-local, persisted immediately, translated into every intersecting loaded neighbour, and regenerated asynchronously before rebuilding surface, collision and props together.
  - Underground, a signed density field owns a meandering tunnel corridor in every region chunk plus sparse spherical carve deltas. Extraction emits air-facing triangles with consistent winding/normals and a cheaper coarse collision hull (8 m × 4 m × 8 m) on main-thread assembly. Empty or invalid data clears collision instead of leaving an empty physics body.
  - The DIG action lowers the surface heightfield and carves a continuous shaft from the lowered surface into the region's tunnel corridor, so both editable systems meet without duplicating the outdoor ground shell in the cave mesh.
- Versioned region delta storage persists surface, cave, structure and resource categories; saving one category preserves the others, and unloading/reloading restores edits and regenerated cave geometry.
- LOW/BALANCED/HIGH quality profiles adjust shadows, active region radius and assembly budget; project settings target the mobile renderer with MSAA/TAA disabled, a 2048 directional shadow atlas, 1024 positional atlas and anisotropic filtering capped at 1x.
- Automated tests:
  - `tests/earthforge_smoke_test.gd`: terrain data sizes, shared-edge heights, LOD selection, cave carving/extraction, delta-store round trips, environment/weather setup, gameplay probes and mobile profiles.
  - `tests/expedition_progression_test.gd`: progression objectives and persistence.
  - `tests/terrain_graphics_test.gd`: shared boundaries across signs and mixed LODs, seed determinism, triangle index validity, finite vertices/normals, world-space height sampling, river bed/water winding, collision mirroring the ground, skirts, excavation mesh/collision parity, repeated digging, boundary propagation, density underground guarantees, cave air-facing geometry and collision safety, save/unload/reload persistence, LOD transition rebuilds, shader/scene loading, procedural prop winding/normals and day/night/weather environment changes.
- `.github/workflows/android-apk.yml` runs all three headless test scripts before the Android ARM64 debug APK export and content-pack export.

## Remaining work
1. Unified single-representation SDF for surface and caves (the current system is a deliberate hybrid: heightfield surface + 3D cave density field joined by an excavated shaft).
2. Neighbour-aware LOD transition stitching and LOD morphing beyond double-sided skirts, plus independent lower-resolution terrain collision.
3. Longer traversal, cancellation, region pooling and memory-bound stress coverage for streaming.
4. On-device shader compilation verification, visual review and sustained Moto G96 / Snapdragon 7s Gen 2 / Adreno 710 frame-time and thermal measurements.
5. Thermal-aware quality adaptation and broader device/battery profiling.

## Performance policy
- No per-frame world regeneration.
- No per-tree independent physics body; repeated vegetation uses shared meshes and MultiMesh batches.
- Keep worker threads to pure data computation; create Godot scene, rendering and physics resources on the main thread.
- Keep main-thread assembly incremental; one expensive callback can still exceed its budget.
- Target 60 FPS, report measured frame-time percentiles and thermal behaviour.

## Current truth
Local headless Godot 4.8 runs pass the smoke, progression and terrain/graphics regression suites. Headless mode uses a dummy renderer, so shader compilation on a real Vulkan/GLES mobile GPU, on-device visuals and device frame rates are **not** verified locally. The Android APK export and the new regression step run in GitHub Actions; check the latest workflow run for the current commit result. The surface and cave editors remain a hybrid heightfield-plus-density design rather than one unified SDF. Quality adaptation is FPS-based rather than thermal-aware, and no measured phone performance is claimed.
