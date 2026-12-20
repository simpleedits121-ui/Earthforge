using System;
using System.Collections;
using System.Net;
using System.Net.Sockets;
using System.Text;
using UnityEngine;
using UnityEngine.SceneManagement;

// Add this component to one active GameObject in a Unity scene.
// Emits schema-v1 events to the standalone Cockpit APK on loopback UDP.
public sealed class GameTestCockpitBridge : MonoBehaviour
{
    private const int CommandPort = 43127;
    private const int EventPort = 43128;
    private UdpClient sender;
    private UdpClient receiver;
    private float elapsed;
    private float frameTimeSum;
    private int frameCount;
    private bool sessionActive;
    private string sessionId = "";
    private float sessionStarted;
    private string projectId;

    private void Awake()
    {
        DontDestroyOnLoad(gameObject);
        projectId = Application.identifier;
        sender = new UdpClient();
        sender.Connect(IPAddress.Loopback, EventPort);
        receiver = new UdpClient(CommandPort);
        receiver.Client.Blocking = false;
        Emit("monitor_started", new
        {
            engine = "unity",
            engine_version = Application.unityVersion,
            adapter_version = "0.1.0",
            platform = Application.platform.ToString(),
            device_model = SystemInfo.deviceModel,
            processor = SystemInfo.processorType,
            renderer = SystemInfo.graphicsDeviceName
        });
    }

    private void Update()
    {
        PollCommands();
        elapsed += Time.unscaledDeltaTime;
        frameTimeSum += Time.unscaledDeltaTime;
        frameCount++;
        if (elapsed >= 1f)
        {
            Emit("telemetry", new
            {
                fps = Mathf.RoundToInt(frameCount / Mathf.Max(elapsed, 0.001f)),
                average_frame_time_ms = frameTimeSum * 1000f / Mathf.Max(frameCount, 1),
                sample_duration_seconds = elapsed,
                static_memory_bytes = GC.GetTotalMemory(false),
                object_count = FindObjectsOfType<GameObject>().Length,
                test_session_active = sessionActive
            });
            elapsed = 0f;
            frameTimeSum = 0f;
            frameCount = 0;
        }
    }

    private void PollCommands()
    {
        if (receiver == null || receiver.Available <= 0) return;
        try
        {
            IPEndPoint remote = new IPEndPoint(IPAddress.Loopback, 0);
            string command = Encoding.UTF8.GetString(receiver.Receive(ref remote)).Trim();
            switch (command)
            {
                case "start_test_session":
                    if (!sessionActive)
                    {
                        sessionActive = true;
                        sessionId = Guid.NewGuid().ToString("N");
                        sessionStarted = Time.realtimeSinceStartup;
                        Emit("test_session_started", new { });
                    }
                    break;
                case "stop_test_session":
                    if (sessionActive)
                    {
                        float duration = Time.realtimeSinceStartup - sessionStarted;
                        Emit("test_session_stopped", new { duration_seconds = duration });
                        sessionActive = false;
                        sessionId = "";
                    }
                    break;
                case "reload_scene":
                    Emit("command", new { name = command, accepted = true });
                    SceneManager.LoadScene(SceneManager.GetActiveScene().buildIndex);
                    break;
                case "capture_screenshot":
                    StartCoroutine(CaptureScreenshot());
                    break;
            }
        }
        catch (SocketException) { }
        catch (Exception e) { ReportError(e.Message, "command_receiver"); }
    }

    private IEnumerator CaptureScreenshot()
    {
        yield return new WaitForEndOfFrame();
        string path = System.IO.Path.Combine(Application.persistentDataPath, "cockpit_capture.png");
        ScreenCapture.CaptureScreenshot(path);
        Emit("screenshot", new { path = "app-private://cockpit_capture.png", status = "requested" });
    }

    public void ReportError(string message, string context = "")
    {
        Emit("reported_error", new { message, context });
    }

    private void Emit(string eventName, object values)
    {
        try
        {
            string payload = JsonUtility.ToJson(new Envelope
            {
                schema_version = 1,
                event_name = eventName,
                unix_time = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0,
                project_id = projectId,
                project_name = Application.productName,
                session_id = sessionId,
                payload_json = JsonUtility.ToJson(values)
            });
            // Flatten payload fields into the event envelope for schema-v1 consumers.
            string flat = payload.Replace("\"event_name\":", "\"event\":");
            sender.Send(Encoding.UTF8.GetBytes(flat), flat.Length);
        }
        catch (Exception e) { Debug.LogWarning("Cockpit bridge send failed: " + e.Message); }
    }

    [Serializable]
    private sealed class Envelope
    {
        public int schema_version;
        public string event_name;
        public double unix_time;
        public string project_id;
        public string project_name;
        public string session_id;
        public string payload_json;
    }

    private void OnDestroy()
    {
        sender?.Close();
        receiver?.Close();
    }
}
