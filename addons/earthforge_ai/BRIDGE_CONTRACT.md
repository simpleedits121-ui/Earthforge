# EARTHFORGE AI bridge contract

## Local proposal format

An external bridge or a manually synced ChatGPT-generated proposal may submit one proposed whole-file replacement at `res://.earthforge_ai/pending_proposal.json`:

```json
{
  "proposal_id": "unique-id",
  "summary": "Explain the change and why it is needed",
  "target_path": "res://scripts/example.gd",
  "content": "complete replacement file contents"
}
```

The editor dock polls the file. It does not modify project files until the user presses **Approve & apply**. The cockpit displays the original and proposed contents in separate preview tabs. **Reject** archives the proposal without changing the target. Before applying, the dock saves a backup under `user://earthforge_ai/proposals`.

Safety checks restrict targets to existing project files with selected text extensions, reject parent traversal, block `project.godot` and the `.godot` cache, and reject proposal bodies larger than 1 MB. Native code, binaries and arbitrary shell commands are not supported.

## Current ChatGPT connection

The available integration is the connected GitHub connector:
- ChatGPT can inspect the EARTHFORGE repository and feature branch.
- ChatGPT can prepare a commit or pull request for review.
- The user syncs or applies the reviewed changes to the Android Godot project.
- Diagnostics can be copied from the cockpit and pasted into the ChatGPT conversation for analysis.

The GitHub connector does **not** provide direct access to the phone's local Godot process, continuous screen streaming, or automatic local file synchronization. A direct live bridge would need an authenticated service reachable from ChatGPT and a trusted Android-side client. Do not expose an unauthenticated filesystem writer or put a long-lived GitHub/API secret inside the Godot project.
