# EARTHFORGE AI bridge contract

An external bridge may submit one proposed whole-file replacement at `res://.earthforge_ai/pending_proposal.json`:

```json
{
  "proposal_id": "unique-id",
  "summary": "Explain the change and why it is needed",
  "target_path": "res://scripts/example.gd",
  "content": "complete replacement file contents"
}
```

The editor dock polls the file. It does not modify project files until the user presses **Approve & apply**. **Reject** archives the proposal without changing the target. Before applying, the dock saves a backup under `user://earthforge_ai/proposals`.

Safety checks restrict targets to existing project files with selected text extensions, reject parent traversal, and block `project.godot` and the `.godot` cache. Native code, binaries and arbitrary shell commands are not supported.

This JSON file is a handoff contract, not a live ChatGPT connection. A separate authenticated bridge/MCP endpoint is still needed to deliver diagnostics/screenshots to ChatGPT and write proposal files. Do not expose an unauthenticated filesystem writer to a network. The bridge must authenticate, validate paths and leave final approval to the editor UI.
