# EARTHFORGE Engine (EFE)
Dedicated Android-first game engine foundation. Existing Godot game remains preserved; this work is isolated on branch engine-foundation.

Build host tests:
```sh
cmake -S engine -B engine/build -DCMAKE_BUILD_TYPE=Release
cmake --build engine/build --parallel
ctest --test-dir engine/build --output-on-failure
```
This is an early C++20 foundation, not a finished or device-validated engine. Read docs/CURRENT_STATE.md before continuing.