# Game Test Cockpit — standalone Android APK

This is a separate Android application. It is not bundled into, or installed as part of, the game APK. The game remains independently installable.

## Current bridge

- Cockpit listens on loopback UDP port 43128 for JSON diagnostic events.
- Compatible Godot games run the optional adapter and emit telemetry/events to that port.
- Cockpit sends test commands to loopback UDP port 43127.
- Commands supported by the Godot adapter: start/stop test session, reload current scene, capture screenshot.
- The cockpit does not need access to the game's private files and does not read or modify the game APK.

Both apps must run on the same Android device. Android loopback networking behavior must be validated on the target OS/device. The cockpit receiver is active while its activity is open; this first version is not a background monitoring service.

## Build

Open this folder as a Gradle Android project with JDK 17 and Android SDK Platform 35, then build the app debug variant. Or, with a compatible Gradle 8.9 installation:

    gradle assembleDebug

Expected output: app/build/outputs/apk/debug/app-debug.apk.

A GitHub Actions workflow builds the debug APK on pushes to this feature branch and exposes it as the `game-test-cockpit-debug-apk` workflow artifact. The source has not yet been compiled or run on the target phone in this development session.

## Important limitations

- This first standalone APK is a Godot bridge client, not a universal tester for arbitrary games.
- Other engines need their own adapters that emit the shared schema in ../addons/earthforge_ai/REPORT_SCHEMA.md.
- A normal exported game APK cannot expose editor source files for AI code patching. Code proposals remain a source-project/editor workflow and require explicit approval there.
- Screen capture of unrelated apps, arbitrary input injection, and background monitoring are not included. Android permissions and platform restrictions apply.
