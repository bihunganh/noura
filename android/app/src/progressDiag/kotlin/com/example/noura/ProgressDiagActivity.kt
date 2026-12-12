package com.example.noura

import android.content.Intent
import android.os.Process
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.UUID
import org.json.JSONObject

/** Inactive until a separately authorized device install/start. Synthetic-only. */
class ProgressDiagActivity : FlutterActivity() {
    private val run = "3092047e-527b-4338-b2dc-ac8a92c6a55e"
    private var channel: MethodChannel? = null
    private var ready = false
    private var sequence = 0
    private val instance = UUID.randomUUID().toString()

    private fun action(i: Intent): String? {
        if (packageName != "com.example.noura.progressm3diag" || i.getStringExtra("np_run_id") != run) return null
        val a = i.getStringExtra("np_action") ?: return null
        val fixed = setOf("NP01.stage", "NP01.inspect", "NP02.begin", "NP02.resume", "NP03.begin", "NP03.resume",
            "NP04.notFound.begin", "NP04.notFound.resume", "NP04.unknown.begin", "NP04.unknown.resume",
            "NP04.rejected.begin", "NP04.rejected.resume", "NP04.error.begin", "NP04.error.resume",
            "NP05.probe", "NP06.probe", "NP07.stage", "NP07.inspect", "NP08.probe")
        return if (a in fixed) a else null
    }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "noura.progress.native.diag")
        channel!!.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "identity" -> result.success("$packageName/$run")
                    "ready" -> { ready = true; result.success(action(intent)) }
                    "digest" -> {
                        val value = call.arguments as? String ?: error("shape")
                        require(value.length <= 32768)
                        result.success(MessageDigest.getInstance("SHA-256").digest(value.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) })
                    }
                    "checkpoint" -> {
                        val value = call.arguments as? String ?: error("shape")
                        require(value.length <= 4096)
                        val json = JSONObject(value)
                        val allowed = setOf("action", "checkpoint", "row_sha256", "executes", "lookups", "real_disk_full", "auth_requests", "schema_version", "synchronous_full", "engine")
                        require(json.keys().asSequence().all { it in allowed })
                        json.put("run_id", run).put("pid", Process.myPid()).put("instance_id", instance).put("sequence", ++sequence)
                        val file = File(filesDir, "np-$instance-$sequence.json")
                        check(file.createNewFile())
                        FileOutputStream(file).use { out -> out.write(json.toString().toByteArray(Charsets.UTF_8)); out.fd.sync() }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) { result.error("NP_STOP", "Preserve synthetic evidence.", null) }
        }
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (ready) action(intent)?.let { channel?.invokeMethod("command", it) }
    }
}
