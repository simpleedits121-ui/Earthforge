# EARTHFORGE AI Cockpit (prototype)

This add-on is isolated under `addons/earthforge_ai`. It does not alter terrain generation, world streaming, cave simulation, or gameplay scripts.

## Enable

1. Open the EARTHFORGE project in Godot.
2. Open Project > Project Settings > Plugins.
3. Enable **EARTHFORGE AI Cockpit**.
4. Add an Autoload named `EarthforgeAIMonitor` pointing to `res://addons/earthforge_ai/runtime_monitor.gd`.
5. Run the game. The editor dock will display telemetry written to `user://earthforge_ai/diagnostics.jsonl`.

## Included now

- Editor dock with diagnostic log view and copy-report action.
- Runtime telemetry: FPS, frame time sample, static memory, object count and node count.
- Explicit error reporting API: `EarthforgeAIMonitor.report_error(message, context)`.
- Loopback UDP commands from the editor dock to the running game: reload the current scene and capture a viewport screenshot.
- No automatic code edits. Future AI-generated changes must be reviewed and explicitly approved.

## Limits / next integration

- This is not yet a ChatGPT connection or continuous editor-screen streaming. It provides the local runtime diagnostics/control foundation.
- The screenshot is saved to `user://earthforge_ai/latest_viewport.png`; it is not automatically transmitted to ChatGPT.
- Engine errors are not globally intercepted by this GDScript monitor; call `report_error` for errors in project systems, and use the Godot Output panel for engine/script parser errors.
- Runtime and editor `user://` locations must be the same for the dock to read the report. If Android isolates them, the next step is a shared local bridge/export path.
- Scene reload is supported; arbitrary live GDScript/native-code hot reload is not promised.
- Validate in the exact Godot editor build used by the project before relying on it in production.
