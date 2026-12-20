# Unity adapter (starter)

Copy `GameTestCockpitBridge.cs` into the Unity project's `Assets/Scripts/` folder and attach it to one active GameObject in the startup scene. The object persists across scene reloads.

The adapter uses loopback UDP:
- Sends diagnostic JSON to port 43128 for the separate Game Test Cockpit APK.
- Receives test commands on port 43127.
- Supports session start/stop, active-scene reload, screenshot request and a public `ReportError` method.

Enable the Unity Android Internet permission if required by the Unity Player Settings / manifest configuration. Both apps must run on the same Android device. Validate loopback behavior on the target Android version.

This is a starter adapter and has not yet been compiled in a Unity project. Screenshot output is saved in the game's private persistent-data directory; the cockpit receives only a status event and does not read that private file. Unity's object count is sampled via a scene search and may add overhead; disable or replace it for performance-sensitive production tests. The current envelope serializes the payload as JSON text, so consumers should parse `payload_json` until a flattened event serializer is added.
