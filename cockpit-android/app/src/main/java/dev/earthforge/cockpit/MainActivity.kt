package dev.earthforge.cockpit

import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import kotlin.concurrent.thread

class MainActivity : Activity() {
    private val gamePort = 43127
    private val cockpitPort = 43128
    private var receiver: DatagramSocket? = null
    @Volatile private var listening = true
    private lateinit var status: TextView
    private lateinit var fps: TextView
    private lateinit var memory: TextView
    private lateinit var project: TextView
    private lateinit var events: TextView
    private lateinit var session: TextView
    private lateinit var errorCount: TextView
    private var receivedEvents = 0
    private var reportedErrors = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        buildDashboard()
        startReceiver()
    }

    private fun buildDashboard() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(22, 24, 22, 18)
            setBackgroundColor(Color.rgb(13, 18, 29))
        }
        fun label(value: String, size: Float, color: Int = Color.WHITE) =
            TextView(this).apply { text = value; textSize = size; setTextColor(color) }
        root.addView(label("GAME TEST COCKPIT", 23f))
        root.addView(label("Standalone Android controller · bridge v1", 12f, Color.LTGRAY))
        status = label("Waiting for game bridge on 127.0.0.1:$cockpitPort", 13f, Color.rgb(255, 190, 90))
        root.addView(status)
        project = label("Project: —", 16f)
        root.addView(project)
        fps = label("FPS: —", 30f, Color.rgb(100, 220, 180))
        memory = label("Memory: —", 17f)
        root.addView(fps); root.addView(memory)
        val controls = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        fun action(text: String, command: String) {
            controls.addView(Button(this).apply {
                this.text = text
                setOnClickListener { sendCommand(command) }
            })
        }
        action("Start test session", "start_test_session")
        action("Stop test session", "stop_test_session")
        action("Reload game scene", "reload_scene")
        action("Capture game screenshot", "capture_screenshot")
        root.addView(controls)
        root.addView(label("LIVE DIAGNOSTIC EVENTS", 14f))
        events = label("No events received yet. Open a compatible game with the bridge enabled.", 12f, Color.LTGRAY)
        val scroll = ScrollView(this)
        scroll.addView(events)
        root.addView(scroll, LinearLayout.LayoutParams(-1, 0, 1f))
        setContentView(root)
    }

    private fun startReceiver() {
        thread(name = "cockpit-udp-receiver") {
            try {
                val socket = DatagramSocket(cockpitPort, InetAddress.getByName("127.0.0.1"))
                receiver = socket
                val buffer = ByteArray(65507)
                while (listening) {
                    val packet = DatagramPacket(buffer, buffer.size)
                    socket.receive(packet)
                    val raw = String(packet.data, packet.offset, packet.length, Charsets.UTF_8)
                    runOnUiThread { consumeEvent(raw) }
                }
            } catch (e: Exception) {
                if (listening) runOnUiThread { status.text = "Bridge receiver error: ${e.message}" }
            }
        }
    }

    private fun consumeEvent(raw: String) {
        try {
            val item = JSONObject(raw)
            val event = item.optString("event", "event")
            receivedEvents++
            if (event == "reported_error") reportedErrors++
            val sessionId = item.optString("session_id", "")
            when (event) {
                "test_session_started" -> session.text = "Session: RUNNING · " + sessionId.take(12)
                "test_session_stopped" -> session.text = "Session: stopped"
                "monitor_started" -> session.text = "Session: bridge connected"
            }
            errorCount.text = "Reported errors: $reportedErrors · Events: $receivedEvents"
            project.text = "Project: ${item.optString("project_name", "Unknown")}"
            if (event == "telemetry") {
                val rate = item.optInt("fps", -1)
                fps.text = if (rate < 0) "FPS: —" else "FPS: $rate"
                val bytes = item.optLong("static_memory_bytes", -1)
                memory.text = if (bytes >= 0) "Memory: ${"%.1f".format(bytes / 1048576.0)} MB" else "Memory: —"
                status.text = "LIVE · ${item.optString("platform", "game runtime")}"
            }
            events.text = "${event}: ${raw.take(1800)}\n\n" + events.text.take(12000)
        } catch (_: Exception) {
            events.text = "Unparsed bridge packet: ${raw.take(500)}\n\n" + events.text
        }
    }

    private fun sendCommand(command: String) {
        thread(name = "cockpit-command") {
            try {
                DatagramSocket().use { socket ->
                    val data = command.toByteArray(Charsets.UTF_8)
                    socket.send(DatagramPacket(data, data.size, InetAddress.getByName("127.0.0.1"), gamePort))
                }
                runOnUiThread { status.text = "Command sent: $command · awaiting game event" }
            } catch (e: Exception) {
                runOnUiThread { status.text = "Command failed: ${e.message}" }
            }
        }
    }

    override fun onDestroy() {
        listening = false
        receiver?.close()
        super.onDestroy()
    }
}
