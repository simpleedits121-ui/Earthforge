# Game Test Cockpit — normalized report schema

Schema version: **1**. Format: newline-delimited JSON (one JSON object per line).
This is the common interchange format for Godot, Unity, Unreal and external Android test adapters.

## Required event envelope

| Field | Type | Meaning |
|---|---|---|
| `schema_version` | integer | Currently `1`. |
| `event` | string | Event type, e.g. `monitor_started`, `telemetry`, `reported_error`. |
| `unix_time` | number | Unix timestamp in seconds. |
| `project_id` | string | Stable, non-secret identifier for the tested project. |
| `project_name` | string | Human-readable game/project name. |

Include `session_id` on events belonging to a test session. Keep it the same from session start through session stop.

## Standard event types

- `monitor_started`: include `engine`, `engine_version`, and adapter version when known.
- `test_session_started`: include `session_id`.
- `telemetry`: include available `fps`, `average_frame_time_ms`, `static_memory_bytes`, `object_count`, `node_count`, and `sample_duration_seconds`. Omit unavailable measurements; never fabricate them.
- `reported_error`: include `message`; add `context`, stack trace, severity and source location when available.
- `screenshot`: include an artifact reference and capture status.
- `test_session_stopped`: include `session_id` and `duration_seconds`.

Adapters may add fields but must not change standard meanings. Units must be explicit in field names. Omit missing values or use `null`.

## Example

```json

{"schema_version":1,"event":"telemetry","unix_time":1797760000,"project_id":"sample-game","project_name":"Sample Game","session_id":"run-001","fps":59,"average_frame_time_ms":16.9,"sample_duration_seconds":1.02}
```

## Safety

- Never include API keys, access tokens, passwords, or private user data.
- Do not put absolute personal filesystem paths in shared reports.
- A report is diagnostic evidence, not proof that a game passed QA.
- Engine adapters must accurately report platform-specific units and limitations.
