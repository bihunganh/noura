package com.example.noura

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

/** Single-use handle. No storage permission, retained URI grant or cached payload. */
class ReviewExport(private val host: Activity, messenger: BinaryMessenger) {
    private var waiting: MethodChannel.Result? = null
    private var destination: Uri? = null
    private val channel = MethodChannel(messenger, "noura/review_export")
    private val code = 5414

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "choose" -> {
                        if (waiting != null || destination != null) {
                            result.error("busy", null, null)
                        } else {
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                                .addCategory(Intent.CATEGORY_OPENABLE)
                                .setType("application/json")
                                .putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                                .putExtra(Intent.EXTRA_TITLE, "NOURA-review.json")
                            waiting = result
                            host.startActivityForResult(intent, code)
                        }
                    }
                    "write" -> {
                        val uri = destination
                        val payload = call.arguments as? String
                        if (uri == null || uri == Uri.EMPTY || payload == null || payload.length > 262144) {
                            result.error("invalid", null, null)
                        } else {
                            // Bound size, private chooser result only. Retain the lock
                            // until Flutter releases the handle after this write.
                            destination = Uri.EMPTY
                            Thread {
                                val saved = try {
                                    val stream = host.contentResolver.openOutputStream(uri, "wt")
                                        ?: throw IOException()
                                    stream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
                                    true
                                } catch (_: Exception) { false }
                                host.runOnUiThread { result.success(saved) }
                            }.start()
                        }
                    }
                    "release" -> { destination = null; result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                waiting = null
                destination = null
                result.error("unavailable", null, null)
            }
        }
    }

    fun receive(request: Int, status: Int, data: Intent?): Boolean {
        if (request != code) return false
        val reply = waiting ?: return true
        waiting = null
        destination = data?.data?.takeIf { status == Activity.RESULT_OK && it.scheme == "content" }
        reply.success(destination != null)
        return true
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        waiting?.success(false)
        waiting = null
        destination = null
    }
}
