# Current State
Checkpoint: initial C++20 foundation scaffold. Branch: engine-foundation.

Implemented: CMake project; minimal lifecycle API; in-memory voxel edit override prototype; add-on interface contract; smoke test; CI workflow.

Not implemented: Android app, Vulkan renderer, chunked density/SDF terrain, meshing, physics, player controller, streaming, persistence, add-on loading/permissions/sandbox, editor or production profiling.

Verification: no build/test result claimed. GitHub Actions is configured for first host build/test.

Next exact task: inspect CI result and fix failures; then implement chunked volumetric terrain data and edit invalidation tests before selecting a meshing backend.

Continuation: read MASTER_SPEC.md, DECISIONS.md and this file; inspect latest commit and CI. Never infer planned systems exist.