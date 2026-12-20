# Game Test Cockpit — 5-minute device validation

Run this on a **copy** of a Godot project first. Do not test against the only copy of EARTHFORGE.

## Setup

1. Copy `addons/earthforge_ai` into the test project's `res://addons/` folder.
2. Add `res://addons/earthforge_ai/runtime_monitor.gd` as an autoload named `EarthforgeAIMonitor`.
3. Enable **Game Test Cockpit** under Project Settings → Plugins.
4. Run the project and open the Game Test Cockpit dock.

## Quick checks

- [ ] The dock opens and displays the correct project name.
- [ ] Runtime telemetry appears after the game runs; FPS and memory values update.
- [ ] **Start test** creates a `test_session_started` event with a session ID.
- [ ] **Stop test** creates a matching `test_session_stopped` event with duration.
- [ ] **Capture game** creates `user://earthforge_ai/latest_viewport.png` in the runtime data location.
- [ ] **Reload scene** reloads the current scene.
- [ ] A script calling `get_node_or_null("/root/EarthforgeAIMonitor").report_error(...)` adds a `reported_error` record.
- [ ] **Copy session report** copies the latest diagnostic records.

## Approval safety check

1. In the test project, create a disposable text file such as `res://cockpit_approval_test.cfg`.
2. Create `res://.earthforge_ai/pending_proposal.json` with a unique `proposal_id`, a summary, that target path, and replacement text.
3. Confirm the dock shows both original and proposed content and does not change the target before approval.
4. Change the target file outside the cockpit, then press **Approve & apply**. Approval must be blocked because the preview is stale.
5. Refresh the proposal, review it again, then approve. Confirm a backup exists under `user://earthforge_ai/proposals/` and the target contains the approved text.
6. Repeat with a disposable proposal and press **Reject**. Confirm the target remains unchanged.

## Known validation limits

This checklist has not been executed on the user's phone. The editor/runtime `user://` locations and loopback UDP command path must be confirmed on the target Godot Android build. No Unity, Unreal, or arbitrary APK adapter is included in this release. A successful Godot test does not certify other engines or games.
