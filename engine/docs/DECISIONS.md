# Architecture Decisions
- Dedicated EARTHFORGE engine, not universal.
- Existing Godot game remains preserved on main; engine work isolated on engine-foundation branch.
- Hybrid heightfield surface plus volumetric density/SDF underground.
- Optional capabilities use versioned add-on API; add-ons do not modify core source.
- Rendering Hardware Interface; Vulkan first.
- 60 FPS is a profiling target, not a promise.
- No third-party dependency until license, Android support and performance are reviewed.