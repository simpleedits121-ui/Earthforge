# Game Test Cockpit bridge contract

The add-on uses a local runtime monitor and a proposal handoff file. Runtime records use schema version 1 as defined in [REPORT_SCHEMA.md](REPORT_SCHEMA.md). The Godot adapter identifies itself as version 0.3.0. A separate Android cockpit client is provided under `cockpit-android/`; it is not embedded in the game APK.

## Commands
The runtime adapter also emits each JSONL event as a UDP datagram to `127.0.0.1:43128`, where the separate cockpit APK can receive it while running. UDP events are best-effort and are not queued when the cockpit is closed.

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
The standalone APK currently supports compatible Godot games using this adapter. Other engines require engine-specific adapters that emit equivalent project, device, performance, error and test-session events. The APK does not access private game files or modify an installed game. ChatGPT can analyse shared reports; this bridge does not provide ChatGPT with a continuous remote device feed.
