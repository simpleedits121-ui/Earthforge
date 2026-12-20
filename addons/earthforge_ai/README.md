# Game Test Cockpit (Godot)

A reusable Godot add-on for EARTHFORGE and other Godot games. It is isolated from gameplay code and can be copied into a separate Godot project.

## Dashboard
- Project name, runtime FPS, static memory, reported-error count and diagnostic-record count.
- Start/stop test-session markers in the JSONL event log.
- Runtime scene reload and on-demand game viewport screenshot.
- Copyable diagnostic report tagged with the current project name.
- AI proposal review with original/proposed file preview tabs and explicit approval.
- Backups before approved whole-file replacements.

## Install in another Godot project
1. Copy the complete `addons/earthforge_ai` folder into the other project's `res://addons/` directory.
2. Add an autoload in Project > Project Settings > Globals > Autoload:
   - Path: `res://addons/earthforge_ai/runtime_monitor.gd`
   - Name: `EarthforgeAIMonitor` (or keep this exact name for compatibility).
3. Enable **Game Test Cockpit** in Project > Project Settings > Plugins.
4. Run the game. Open the cockpit dock and press **Start test** before reproducing a bug; press **Stop test** afterward.
5. Use **Copy session report** to send the log to ChatGPT for analysis.

Each Godot project has its own `user://` data location, so the logs are normally separated by project. Confirm this on the target Android device before relying on it.

## Error reporting from game scripts
Where useful, a game script can call:
```gdscript
if Engine.has_singleton("EarthforgeAIMonitor"):
    EarthforgeAIMonitor.report_error("Inventory item missing", "InventoryUI.gd")
```
For this autoload, the node is accessed by its configured name rather than Engine singleton registry; use:
```gdscript
if get_tree().root.has_node("EarthforgeAIMonitor"):
    get_tree().root.get_node("EarthforgeAIMonitor").report_error("Inventory item missing", "InventoryUI.gd")
```

## What about games made with other engines?
This add-on is Godot-specific. Unity, Unreal, native Android games and APKs need separate adapters:
- Unity: C# diagnostics/performance collector and Editor window.
- Unreal: C++/Blueprint diagnostics adapter and Editor utility panel.
- Android APK / other games: external test harness using Android screen capture, logcat and supported input automation. Access and automation depend on Android permissions and the target app.
All adapters should emit the same normalized test-report format so ChatGPT can compare runs across engines.

## ChatGPT connection and limits
The connected GitHub integration can inspect repository files and prepare reviewed commits/PRs. It does not directly read the phone's running game, stream the editor screen, or sync local files automatically. Share the copied test report or screenshot in ChatGPT for analysis. A truly live bridge needs an authenticated relay and a device-side client; do not embed long-lived API/GitHub secrets in a game project or expose an unauthenticated filesystem writer.

## Validation
The add-on has not yet been run in Godot on the target device. Test a copy of a project first. Runtime/editor `user://` paths and UDP loopback behavior need on-device verification. This is diagnostics and manual smoke-test session support, not automated gameplay QA or a guarantee of frame-rate stability.
