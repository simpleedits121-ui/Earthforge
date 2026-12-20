using System;
using System.Collections;
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Text;
using UnityEngine;
using UnityEngine.SceneManagement;

// Add to one active GameObject in a Unity scene.
public sealed class GameTestCockpitBridge : MonoBehaviour
{
    private const int CommandPort = 43127;
    private const int EventPort = 43128;
    private UdpClient sender;
    private UdpClient receiver;
    private float elapsed, frameTimeSum;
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
        Emit("monitor_started", "\"engine\":\"unity\",\"engine_version\":\"" + Escape(Application.unityVersion) +
            "\",\"adapter_version\":\"0.1.1\",\"platform\":\"" + Escape(Application.platform.ToString()) +
            "\",\"device_model\":\"" + Escape(SystemInfo.deviceModel) +
            "\",\"processor\":\"" + Escape(SystemInfo.processorType) +
            "\",\"renderer\":\"" + Escape(SystemInfo.graphicsDeviceName) + "\"");
    }

    private void Update()
    {
        PollCommands();
        elapsed += Time.unscaledDeltaTime;
        frameTimeSum += Time.unscaledDeltaTime;
        frameCount++;
        if (elapsed >= 1f)
        {
            Emit("telemetry",
                "\"fps\":" + (frameCount / Mathf.Max(elapsed, 0.001f)).ToString("F0", CultureInfo.InvariantCulture) +
                ",\"average_frame_time_ms\":" + (frameTimeSum * 1000f / Mathf.Max(frameCount, 1)).ToString("F2", CultureInfo.InvariantCulture) +
                ",\"sample_duration_seconds\":" + elapsed.ToString("F2", CultureInfo.InvariantCulture) +
                ",\"static_memory_bytes\":" + GC.GetTotalMemory(false) +
                ",\"test_session_active\":" + (sessionActive ? "true" : "false"));
            elapsed = 0f; frameTimeSum = 0f; frameCount = 0;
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
                        Emit("test_session_started", "");
                    }
                    break;
                case "stop_test_session":
                    if (sessionActive)
                    {
                        float duration = Time.realtimeSinceStartup - sessionStarted;
                        Emit("test_session_stopped", "\"duration_seconds\":" + duration.ToString("F2", CultureInfo.InvariantCulture));
                        sessionActive = false; sessionId = "";
                    }
                    break;
                case "reload_scene":
                    Emit("command", "\"name\":\"reload_scene\",\"accepted\":true");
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
        Emit("screenshot", "\"artifact\":\"app-private://cockpit_capture.png\",\"status\":\"requested\"");
    }

    public void ReportError(string message, string context = "")
    {
        Emit("reported_error", "\"message\":\"" + Escape(message) + "\",\"context\":\"" + Escape(context) + "\"");
    }

    private void Emit(string eventName, string fields)
    {
        try
        {
            string json = "{\"schema_version\":1,\"event\":\"" + Escape(eventName) +
                "\",\"unix_time\":" + (DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0).ToString("F3", CultureInfo.InvariantCulture) +
                ",\"project_id\":\"" + Escape(projectId) +
                "\",\"project_name\":\"" + Escape(Application.productName) + "\"" +
                (String.IsNullOrEmpty(sessionId) ? "" : ",\"session_id\":\"" + Escape(sessionId) + "\"") +
                (String.IsNullOrEmpty(fields) ? "" : "," + fields) + "}";
            byte[] bytes = Encoding.UTF8.GetBytes(json);
            sender.Send(bytes, bytes.Length);
        }
        catch (Exception e) { Debug.LogWarning("Cockpit bridge send failed: " + e.Message); }
    }

    private static string Escape(string value)
    {
        if (value == null) return "";
        return value.Replace("\\", "\\\\").Replace("\"", "\\\"")
            .Replace("\n", "\\n").Replace("\r", "\\r").Replace("\t", "\\t");
    }

    private void OnDestroy()
    {
        sender?.Close();
        receiver?.Close();
    }
}
