# EARTHFORGE full-scope acceptance checklist

This checklist is the project-level completion ledger. It measures accepted player-facing capability, not source size or commit count. It is intentionally conservative: **complete** requires both an implementation and a repeatable automated check or an explicitly recorded device test. **Partial** means a documented foundation exists but one or more exit criteria are missing. **Not started / not demonstrated** receives no credit.

## Scoring

There are 20 equally weighted workstreams (5 points each). Complete = 5 points, partial = 2.5 points, not demonstrated = 0. The score is a planning baseline from repository evidence, not a claim that the game is playable end-to-end or that a milestone has been met. Re-score only when code, tests, or device evidence changes.

**Baseline at commit `3e8cef8bcbfa5cdd1bbb54bf1638c128fa95b2ad`: 2 complete, 13 partial, 5 not demonstrated = 37.5 / 100.** This is below the requested 80% milestone.

| # | Workstream | Status | Evidence and remaining acceptance criteria |
|---:|---|---|---|
| 1 | Player movement, touch camera and survival meters | Partial | `scripts/world.gd` implements touch movement/look, jump, sprint/stamina, hunger, thirst and warmth. Complete when controls, death/respawn and all survival states are covered by repeatable gameplay tests. |
| 2 | Deterministic procedural surface terrain | Partial | Terrain data generation and shared-edge height smoke checks exist. Complete when seed reproducibility, boundaries, materials and generation failure cases are covered. |
| 3 | Continuous region streaming and lifecycle | Partial | Worker generation, region loading/unloading and deferred jobs are documented. Complete when long-distance traversal, cancellation, pooling, memory bounds and save/reload across region boundaries are tested. |
| 4 | Neighbour-aware terrain LOD transitions | Partial | Four grid resolutions, neighbour balancing and skirts exist. Full transition stitching/morphing is explicitly absent. Complete with crack-free transition geometry and automated edge tests for all neighbour configurations. |
| 5 | Underground density field and cave extraction | Partial | Signed-density field, carve deltas, marching-tetrahedra visuals and coarser collision have smoke coverage. Complete with robust cave traversal, collision fidelity and performance tests. |
| 6 | Unified surface-to-underground volumetric terrain | Not demonstrated | README explicitly says surface excavation is still a heightfield edit plus overlapping cave carve spheres, not one unified SDF. Complete when one density representation drives surface, caves, edits, collision and persistence. |
| 7 | Persistent terrain and cave editing | Partial | Sparse surface and cave edits persist; tests cover round trips and category merging. Complete with cross-region edits, rollback/recovery, boundary edits and repeated load/save regression coverage. |
| 8 | Building placement, removal and structure persistence | Partial | Collidable foundations and per-region records exist. Complete with snapping, blueprint placement, overlap/validity checks, broader pieces and robust transaction tests. |
| 9 | Resource nodes and harvesting | Partial | Deterministic nodes and harvested-ID persistence are documented. Complete with respawn rules, tool/resource balancing and failure-injection coverage of world + inventory transactions. |
| 10 | Crafting and tool progression | Partial | Pickaxe crafting and durability/resource costs exist. Complete with a full recipe system, unlocks, validation and UI/test coverage. |
| 11 | Player/world save persistence and crash recovery | Partial | Versioned snapshots, journal/temp/backup replacement and migration are documented and smoke-tested. Complete with injected interruption at every write stage, corruption recovery, and end-to-end world/inventory atomicity tests. |
| 12 | Save-slot management | Partial | Slot IDs, index, metadata, activation and migration exist; automated tests cover create/activate. Active-slot UI, deletion, backup management and safe live-world switching remain. |
| 13 | Day/night, seasons and deterministic climate state | Complete | Climate transitions, season boundaries, deterministic seed behavior and state round-trip are covered by the repository smoke test. This does not include visible weather effects. |
| 14 | Visible weather and atmospheric response | Not demonstrated | Weather state changes simulation modifiers, but README says visible rain/fog effects remain future work. Complete with mobile-scaled effects, visibility changes and tested weather transitions in scene. |
| 15 | Wildlife AI and ecological interactions | Not demonstrated | No implemented wildlife system is evidenced in the current project overview. Complete with deterministic spawning, needs/behaviours, flee/forage, despawn and save/reload rules. |
| 16 | Vegetation growth and environmental response | Partial | Procedural foliage and wind shader exist; regrowth and climate-driven vegetation response are not demonstrated. Complete with persistent growth/harvest cycles and weather/season response. |
| 17 | Player progression and exploration goals | Not demonstrated | No integrated progression loop, unlock tree, objectives or milestones are evidenced. Complete with persisted progression, unlock gating and a playable early-to-mid-game loop. |
| 18 | Mobile quality/performance governor | Partial | FPS-driven quality tiers, shadow and render-scale settings exist. Thermal-aware control and measured Moto G96 budgets are absent. Complete with sustained-device profiling, thermal adaptation and memory/frame-time targets. |
| 19 | Android ARM64 packaging pipeline | Complete | GitHub Actions run #33 for `3e8cef8bcbfa5cdd1bbb54bf1638c128fa95b2ad` passed Godot 4.8 import, smoke tests, Android ARM64 APK export, artifact upload and content-pack export. This verifies CI packaging, not physical-device behaviour. |
| 20 | Real Moto G96 runtime, thermal and usability validation | Not demonstrated | No current device-session evidence is available. Complete only after recording sustained FPS/frame times, temperature/thermal state, memory, input, save recovery and gameplay checks on the target phone. |

## Milestone gate: 80%

The 80% gate is reached only when the weighted score is at least 80 **and** the following critical systems are not merely partial: unified surface/cave editing, safe save-slot switching/recovery, core survival progression, wildlife/environment interaction, and Android runtime stability. A high score cannot waive a critical gate.

## Verification record

- Repository head audited: `3e8cef8bcbfa5cdd1bbb54bf1638c128fa95b2ad`.
- Workflow run #33: [GitHub Actions](https://github.com/simpleedits121-ui/Earthforge/actions/runs/50698303276) — successful.
- Godot version in CI: 4.8 stable.
- CI verified: editor import/script error scan, smoke test, Android ARM64 APK export, APK artifact upload, content-pack export.
- Not verified by CI: interactive Moto G96 runtime, thermal performance, long-session streaming stability, or end-to-end player experience.

Update this ledger in the same change as meaningful feature work. Do not promote a row to complete based on code presence alone.
