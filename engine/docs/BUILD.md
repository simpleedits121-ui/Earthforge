# Build
Host: `cmake -S engine -B engine/build -DCMAKE_BUILD_TYPE=Release && cmake --build engine/build --parallel && ctest --test-dir engine/build --output-on-failure`.

Android NDK native cross-compile: configure CMake with `$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake`, `ANDROID_ABI=arm64-v8a`, `ANDROID_PLATFORM=android-26`, `EFE_BUILD_TESTS=OFF`. This does not yet create an APK, initialize Vulkan or prove device runtime compatibility.