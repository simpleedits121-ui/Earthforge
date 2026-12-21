# EARTHFORGE Engine — Master Specification

Dedicated game-specific engine, not universal. Android first; reference Moto G96 5G, Snapdragon 7s Gen 2, Adreno 710, Android 16. Vulkan is intended first graphics backend. 60 FPS is a measured target, not a guarantee.

Core: lifecycle/platform, memory/resources/jobs, ECS, RHI/Vulkan, world, physics/collision, input/camera/animation/audio integration, diagnostics and add-on manager.

World: continuous streaming with configurable vertical limits; heightfield surface plus volumetric density/SDF underground; caves, tunnels, overhangs; arbitrary up/down/sideways/diagonal digging; block placement/removal on floors, walls and ceilings. Terrain data is authoritative; meshes are derived caches. Local edits invalidate affected chunks and neighbors. Save/load preserves edits with versioned migration.

Add-ons: optional advanced destruction, vehicles, NPC intelligence, weather, multiplayer and creator tools. Versioned API, explicit permissions and dependency declarations. Disabled add-ons do not execute or allocate runtime resources. Native add-ons are trusted code, not sandboxed; untrusted extensions require restricted scripting.

C++20 core, Kotlin/NDK integration later, CMake, RHI with Vulkan first. Review licenses and Android compatibility. Preserve the existing Godot project. A feature is complete only after reproducible build, tests and relevant device validation.