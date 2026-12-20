# EARTHFORGE AI Cockpit

This add-on is isolated under `addons/earthforge_ai`; it does not modify terrain generation or gameplay systems.

## Included
- Editor dock with runtime diagnostic display and copy action.
- Runtime telemetry: FPS, frame-time sample, static memory, object count and node count.
- Local UDP commands to reload the running scene and capture a game viewport screenshot.
- AI proposal review queue with explicit Approve/Reject controls and backup before applying approved text-file replacements.

## Enable
The branch's `project.godot` registers the runtime monitor as an autoload and enables this editor plugin. Open the project in Godot and check Project > Project Settings > Plugins if the dock is not visible.

## AI proposal queue
See [BRIDGE_CONTRACT.md](BRIDGE_CONTRACT.md). An external bridge writes `res://.earthforge_ai/pending_proposal.json`; the dock polls it and waits for user approval. Rejected proposals are archived without changing project files. Approved proposals are backed up first.

## Limits
- ChatGPT is not yet connected; the proposal JSON is a handoff contract, not a live AI transport.
- Continuous editor-screen streaming is not implemented. Game viewport capture is on demand.
- Engine/parser errors are not globally intercepted by the runtime monitor.
- Editor/runtime `user://` paths may differ on Android.
- Scene reload is supported; arbitrary live code/native hot reload is not promised.
- This plugin has not been executed in a Godot build in this environment. Validate before merging.
