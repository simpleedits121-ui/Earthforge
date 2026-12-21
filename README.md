# EARTHFORGE

Android-first procedural open-world survival game development project.

## World Slice 1.0 — visual-world upgrade and survival foundation

The current Godot source contains:
- Deterministic seeded terrain surface data generated on one worker thread: gradient fBm rolling hills, masked ridged highlands, fine detail and a shared smooth river valley. The same world-space height function drives meshing, collision, river placement, gameplay probes, surface edits and the underground field.
- Four distance-selected terrain grid resolutions (48, 24, 12, 6) with full-attribute double-sided edge skirts; newly streamed cardinal neighbours are constrained to at most one LOD step (2:1 grid ratio) where their existing neighbours allow it, each region retains its actual generated LOD level, and loaded regions are periodically re-evaluated and asynchronously rebuilt when their target LOD changes.
- Main-thread terrain mesh/collision creation and a queued secondary assembly path.
- Worker completion revalidates the resulting region's LOD against the latest camera position and loaded neighbours, queueing a follow-up rebuild when the camera moved during generation.
- Frame-budgeted water/foliage and cave-mesh jobs (one queued step per frame); underground cave extraction is deferred until the camera approaches a region, avoiding expensive invisible cave generation across the initial 3×3 terrain window.
- A deterministic signed-density underground field that never duplicates the outdoor surface, with a meandering tunnel corridor through every region chunk (origin-relative so every tile has caves) and monotonic spherical carve edits.
- River strips build only intersecting tile rows, generate upward-facing indices from emitted vertices and follow the shared river level, avoiding invalid triangles where the river enters or exits a streamed region.
- Sparse 2 m cave edits expanded during density sampling so the 4 m extraction grid can detect edits between its sample points.
- Marching-tetrahedra extraction with a sampled density lattice (each grid vertex is sampled once), outward/air-facing winding and normals, and coarse collision sampled at 8 m × 4 m × 8 m. Separate worker-generated cave visual and collision meshes are created on the main thread; previous collision is detached immediately and empty/invalid data leaves no empty StaticBody or CollisionShape.
- Editable surface excavation lowers the edited region's heightfield mesh and matching collision, propagates across loaded region boundaries, persists immediately and refreshes props/water. DIG also carves a continuous shaft from the lowered surface into that region's tunnel corridor so the excavation opens into the cave network.
- Shared cached graphics assets: world-space grass/soil/rock terrain shader, flowing river water shader, cave strata shader, foliage wind/per-instance-colour shader, rock lichen shader, bark material, procedural tapered trunk/lumpy canopy/conifer tier/rock/grass-blade meshes and deterministic bounded MultiMesh vegetation/rock batches.
- Persistent world-edit system: place/remove collidable wooden foundations, deterministic region resource nodes, harvest wood/stone/ore/herbs into inventory, and persist harvested-node IDs and structure records per region. Region entry restores structures and suppresses previously harvested nodes; region exit cleans transient scene nodes.
- Versioned region delta storage; cave-cell deltas load and save with region lifecycle, and resource harvest records persist independently from structures and terrain.
- Versioned player/world-state persistence stores inventory, tool durability, day/night clock, hunger, thirst, warmth, player position and camera/player rotation.
- In-game WORLDS menu lists persistent save slots, marks the active world, safely saves the current world before switching, and creates a fresh seeded survival world without overwriting existing slots. State is saved every 30 seconds and on world exit; loading restores the latest snapshot while preserving fields written by the edit/inventory system. Dirty writes now hydrate the existing region payload first, so updating terrain, structures or caves cannot erase edits stored in another category; incompatible versions and mismatched region coordinates are rejected safely.
- Mobile-cost procedural terrain material blending grass, soil and rock in world space from slope, altitude and bounded noise octaves; animated river surface shader; deterministic multi-lobed broadleaf/conifer trees, grass, shrubs and rocks drawn through MultiMesh batches with custom bounds to keep draw-call growth bounded. Foliage density is selected from the active mobile quality profile.
- Low-water survival HUD guidance now reports approximate distance and direction to the river, and changes to an explicit riverbank/drink prompt when close enough; starvation and dehydration messages are distinguished.
- Mobile survival controls include stamina-based sprinting and a short rest/recovery action; forage now requires a nearby herb node, drinking checks distance to the actual river corridor, and harvesting commits its region record before removing the resource. Stamina and inventory are included in player-state persistence. The camera uses a wider exploration FOV and extended view distance.
- Wind-deformed foliage shaders animate tree crowns, shrubs and grass without per-instance scripts; dynamic sky, sun/ambient, exponential fog and bounded rain particles follow time of day and climate weather. Quality presets apply shadow distance/enablement, render scale, foliage density, region radius and assembly budget on a 60 FPS target.
- LOW/BALANCED/HIGH quality profiles affecting shadows, render scale, region radius and assembly budget; project settings target the mobile renderer with MSAA/TAA off, bounded shadow atlases and anisotropic filtering capped at 1x.
- Headless regression scripts: `tests/earthforge_smoke_test.gd` (terrain grid counts, shared-edge heights, LOD selection/state, cave edit visibility/extraction/collision safety, river intersection indices, delta-store round trips, environment setup, gameplay probes and save/load) plus `tests/terrain_graphics_test.gd` (seeded terrain determinism, mixed-LOD boundaries across positive/negative coordinates, finite vertices/normals, winding/index validity, world-space height sampling, river water, collision parity, skirts, repeated digging + collision updates, boundary propagation, cave underground/orientation/collision, save/unload/reload persistence, LOD transitions, shader/scene loading, procedural prop winding and day/night/weather environment changes).

## Open and test on Android
1. Open the repository in Godot 4.8 Android Editor (the CI validation version).
2. Import `project.godot` and run the main scene.
3. Use touch movement/look, JUMP, SPRINT, REST, FORAGE, DRINK, DIG, MINE, BUILD, REMOVE and CRAFT controls.
4. Run the regression tests where a Godot command-line runtime is available:
   - `godot --headless --path . --script res://tests/earthforge_smoke_test.gd`
   - `godot --headless --path . --script res://tests/expedition_progression_test.gd`
   - `godot --headless --path . --script res://tests/terrain_graphics_test.gd`

## Honest technical boundaries
- LOD uses distance-selected grids, cardinal-neighbour LOD balancing and skirts, but not full transition stitching or morphing. Conflicting neighbour levels are resolved by minimizing the worst LOD gap; if neighbours differ by more than one step, a perfect local constraint is mathematically impossible until surrounding regions rebalance. Skirts remain the crack-hiding fallback. Shared terrain heights are deterministic; the test script checks matching samples along a shared edge and LOD constraint rules.
- Cave visual extraction remains a coarse 4 m marching-tetrahedra prototype; collision uses an 8 m × 4 m × 8 m sample step to reduce physics geometry. Mesh/collision resource creation still occurs on the main thread and may cause a frame spike; collision simplification can also miss narrow features. Headless tests cannot verify shader compilation, visual fidelity or device frame rates.
- DIG lowers a heightfield crater and carves a sequence of overlapping density spheres steering from the lowered surface to the region's tunnel-corridor centreline; the cave mesh/collision are rebuilt from the updated density snapshot. This connects the two editable systems but remains a hybrid heightfield-plus-density design, not a single unified SDF terrain representation. Surface edit records use numeric center coordinates for JSON portability, and versioned worker results prevent an older in-flight terrain rebuild from overwriting a newer excavation. Building foundations have collision and region-persistent placement/removal. Resource nodes are deterministic per region and harvesting is persisted; inventory and pickaxe durability persist in a versioned player-state file; crafting a pickaxe costs 3 wood and 2 stone, ore mining requires a pickaxe and stone mining consumes durability when equipped (wood can be gathered by hand), and foundations cost 4 wood plus 2 stone.
- Region delta storage now preserves independent terrain, structure and cave categories across successive writes. Terrain deformation, structure placement/removal and resource harvest persistence are wired to gameplay.
- Quality scaling is FPS-driven and not thermal-aware. 60 FPS remains a target, not a measured claim. The current procedural art direction is a mobile-friendly natural-world foundation, not yet comparable to the authored asset density, animation, material fidelity or lighting of RDR2.
- GitHub Actions has successfully performed a Godot 4.8 headless editor import, the repository smoke-test script, and an Android ARM64 APK export for commit `8f78e4abe2093895965f75cb7a3268d564e90e83` (run #5). This does not replace interactive runtime testing or performance/thermal profiling on the Moto G96.

## Phase 4 — deterministic climate foundation
The world now tracks elapsed world days, four seasonal periods, and deterministic weather transitions between clear, overcast, rain and fog. Weather and season modifiers affect sunlight, warmth, hunger and thirst demand. The climate state is versioned and included in player/world snapshots, so loading a save restores the current weather phase and transition timer. Visible presentation uses a dynamic procedural sky, sun/ambient colour and energy, exponential fog density/tint and bounded rain particles (turned off in dry weather); wind-deformed foliage uses a shared shader. These effects are verified by headless state tests only, not yet by on-device visual review.

## Phase 3 — world persistence
Region edits and player state persist independently. Player snapshots include inventory, tool durability, survival meters, day/night time, player position and camera/player rotation. Save slots have validated IDs, a persistent slot index, per-slot world metadata, schema-versioned snapshots and a v1-to-v2 player-state migration path. JSON writes use a write-ahead journal plus temporary-file/backup replacement; the next read can replay an interrupted write. Region deltas accept the previous v1 envelope and normalize it to the current category schema on save. Slot metadata and state are stored under `user://earthforge/worlds/<slot_id>/`.

## Next engineering targets
Active-slot UI and deletion/backup management, richer world-seed migration tooling, structure snapping/blueprints, full neighbour-aware LOD transition stitching, region pooling and on-device profiling.

## Technology policy
Godot remains the playable prototype environment. Android-first and free tooling remain hard constraints. Rust/native acceleration is reserved for systems proven to be bottlenecks by profiling.


### Android installation identity
All prototype APKs use the permanent application ID `com.simpleedits121.earthforge.mobile` and the same development signing certificate stored at `signing/earthforge-debug.keystore`. This is a public, development-only signing key so repeat CI builds can update the installed prototype without Android signature conflicts. Do not use this key for a production release. The Android CI increments `version/code` on every workflow run. If an older APK with a different certificate is already installed under this application ID, uninstall that one once before installing the stable-signed build; future builds will share the stable certificate.

### Wildlife and resource recovery

- Deterministic deer and fox populations are spawned from each world's seed and roam on the loaded terrain.
- Wildlife flees when the player approaches and steers clear of the river corridor.
- Harvested region resources are timestamped and can regrow after five in-game-independent real-time minutes while their region is loaded. The timestamp is stored in the region delta so the regrowth timer survives a reload.
- This is a lightweight prototype ecosystem: animal behaviour is simple roaming/fleeing, not a full food-chain or population simulation.


## Expedition progression bundle

- Four milestone objectives track gathering supplies, establishing shelter, crafting a field tool and opening the underground.
- Progress is awarded only after successful gameplay actions, not button presses.
- Objective counters, milestone completion, survival-day count and best stamina are stored in the existing player snapshot and restored per save slot.
- A standalone headless regression test covers progress, completion and save/load round trips.
- This is a first progression layer, not a complete NPC quest or reward economy.
