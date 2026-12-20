# Game Test Cockpit bridge contract

The add-on uses a local runtime monitor and a proposal handoff file. Runtime records use schema version 1 as defined in [REPORT_SCHEMA.md](REPORT_SCHEMA.md). The Godot adapter identifies itself as version 0.3.0.

## Commands
The editor dock sends loopback UDP commands to port 43127:
- `start_test_session`: writes a session-start event.
- `stop_test_session`: writes a session-stop event and duration.
- `reload_scene`: reloads the current scene.
- `capture_screenshot`: saves the current game viewport to `user://earthforge_ai/latest_viewport.png`.

## Proposal format
An external bridge or manually synced ChatGPT-generated proposal may submit one whole-file replacement at `res://.earthforge_ai/pending_proposal.json`:
```json
{
  "proposal_id": "unique-id",
  "summary": "Explain the change and why it is needed",
  "target_path": "res://scripts/example.gd",
  "content": "complete replacement file contents"
}
```
The editor dock previews original and proposed content. It changes no project file until the user presses **Approve & apply**. Before applying, it checks that the target still matches the exact content shown in the preview, writes a backup, writes a temporary replacement, then renames it into place. Rejection archives the proposal. If a write or archive operation fails, the dock reports the failure instead of silently claiming success.

## Cross-game support
This version supports Godot projects only. Other engines require engine-specific adapters that emit equivalent project, device, performance, error and test-session events. ChatGPT can analyse a shared report; the GitHub connector does not provide live access to the device.
