# EARTHFORGE AI Cockpit

This add-on is isolated under `addons/earthforge_ai`; it does not modify terrain generation or gameplay systems.

## Dashboard
- Runtime FPS, static memory, reported-error count and diagnostic-record count.
- Rolling view of the latest diagnostic records.
- Runtime scene reload and on-demand game viewport screenshot commands.
- Copyable diagnostic session report.
- AI proposal review with separate original/proposed file preview tabs.
- Explicit Approve & apply / Reject controls. No proposal is applied automatically.

## Enable
The branch's `project.godot` registers the runtime monitor as an autoload and enables this editor plugin. Open the project in Godot and check Project > Project Settings > Plugins if the dock is not visible.

## ChatGPT / GitHub workflow
The currently available ChatGPT-to-project connection is the connected GitHub integration, not a direct socket from ChatGPT to the phone:
1. Share or paste the cockpit's copied diagnostic report into the EARTHFORGE ChatGPT conversation, or ask ChatGPT to inspect the connected repository branch.
2. ChatGPT inspects the branch and prepares a focused fix. Changes should be committed to a feature branch or proposed as a pull request, not silently merged into `main`.
3. Sync the proposed change into the local Godot project. For the in-editor approval queue, place the proposal JSON described in `BRIDGE_CONTRACT.md` at `res://.earthforge_ai/pending_proposal.json`.
4. Review the original and proposed file tabs in the cockpit, then explicitly approve or reject.

This is a deliberate human-in-the-loop workflow. The GitHub connector can read and change repository content, but it does not automatically stream the phone's Godot screen or write into the local Android filesystem. A secure remote bridge would require a separately hosted authenticated service and is not included in this add-on.

## Limits and validation
- Continuous editor-screen streaming is not implemented; runtime viewport capture is on demand.
- Engine/parser errors are not globally intercepted by the runtime monitor.
- Editor/runtime `user://` paths may differ on Android; confirm the log path on the target device.
- Scene reload is supported; arbitrary live code/native hot reload is not promised.
- The add-on has not yet been executed in Godot in this environment. Treat this commit as a static implementation pending an on-device validation run.
