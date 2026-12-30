package com.example.noura

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.InputStream
import java.util.Arrays
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** No permissions/cache/original file, URI persistence, Auth or network client. */
class ProgressPhotoPickerPlugin : FlutterPlugin, ActivityAware,
    MethodChannel.MethodCallHandler, PluginRegistry.ActivityResultListener {
    // Deliberately closed independently of Dart. No channel argument can open it.
    private fun nativeGateOpen(): Boolean = (BuildConfig.DEBUG || (BuildConfig.M6_PROFILE_DEV &&
            BuildConfig.BUILD_TYPE == "profile" &&
            BuildConfig.APPLICATION_ID == "com.example.noura.assistantm6dev")) &&
        ((BuildConfig.PROGRESS_PHOTO_NATIVE_ENABLED &&
          BuildConfig.APPLICATION_ID == "com.example.noura.progressm3candidate") ||
         (BuildConfig.M5_RECORDS_DEV && BuildConfig.ASSISTANT_DEV &&
          BuildConfig.APPLICATION_ID == "com.example.noura.assistantm5dev") ||
         (BuildConfig.M6_PRIVATE_PHOTOS && BuildConfig.M5_RECORDS_DEV &&
          BuildConfig.ASSISTANT_DEV && BuildConfig.APPLICATION_ID == "com.example.noura.assistantm6dev"))
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val watchdog = Executors.newSingleThreadScheduledExecutor()
    private var channel: MethodChannel? = null
    private var binding: ActivityPluginBinding? = null
    private var outstanding = false
    private var operation: Pick? = null
    private val code = 0x4e50
    private class Pick(val id: String, var result: MethodChannel.Result?) {
        val stopped = AtomicBoolean(false)
        val signal = CancellationSignal()
        @Volatile var input: InputStream? = null
        @Volatile var reading = false
    }
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "noura.progress.photo.picker")
        channel?.setMethodCallHandler(this)
    }
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val id = args?.get("request_id") as? String
        if (args?.keys != setOf("request_id") || id == null || !Regex("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$").matches(id)) {
            result.error("PHOTO_UNAVAILABLE", "Private photo unavailable", null);return
        }
        if (call.method == "cancel") {
            operation?.takeIf { it.id == id }?.let { cancel(it) }
            result.success(null);return
        }
        if (call.method != "pick") {result.notImplemented();return}
        if (!nativeGateOpen()) {result.error("PHOTO_GATE_CLOSED", "Private photo unavailable", null);return}
        val activity = binding?.activity
        if (activity == null || operation != null || outstanding) {result.error("PHOTO_BUSY", "Private photo unavailable", null);return}
        val pick = Pick(id,result);operation = pick
        val intent = if (Build.VERSION.SDK_INT >= 33) Intent(MediaStore.ACTION_PICK_IMAGES).apply { type = "image/*" }
            else Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                type = "image/*";addCategory(Intent.CATEGORY_OPENABLE)
                putExtra(Intent.EXTRA_MIME_TYPES,arrayOf("image/jpeg","image/png"))
            }
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        try {
            outstanding = true
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent,code)
        } catch (_: Exception) {
            outstanding = false;operation = null
            complete(pick,false)
        }
    }
    private fun complete(pick: Pick, canceled: Boolean, bytes: ByteArray? = null) {
        val result = pick.result;pick.result = null
        try {
            if (result != null) {
                if (bytes != null && !pick.stopped.get()) result.success(mapOf("request_id" to pick.id,"bytes" to bytes))
                else if (canceled) result.success(null)
                else result.error("PHOTO_UNAVAILABLE","Private photo unavailable",null)
            }
        } catch (_: Exception) { /* Engine detached; no raw message or URI. */ }
        finally {bytes?.let { Arrays.fill(it,0.toByte()) }}
    }
    private fun cancel(pick: Pick) {
        pick.stopped.set(true);complete(pick,true)
        // A non-cooperative provider can leave ONE blocked worker. Never grow
        // threads or admit another read until it settles; no UI-thread I/O.
        try {watchdog.execute {try {pick.signal.cancel();pick.input?.close()} catch (_: Exception) {}}} catch (_: Exception) {}
        if (!pick.reading && !outstanding && operation === pick) operation = null
    }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != code || !outstanding) return false
        outstanding = false
        val pick = operation ?: return true
        if (pick.stopped.get()) {operation = null;return true}
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {operation = null;complete(pick,true);return true}
        if (uri.scheme != "content" || (data?.clipData?.itemCount ?: 1) != 1) {operation = null;complete(pick,false);return true}
        val resolver = binding?.activity?.applicationContext?.contentResolver
        if (resolver == null) {operation = null;complete(pick,false);return true}
        pick.reading = true
        val timeout = watchdog.schedule({
            pick.stopped.set(true)
            main.post {complete(pick,false)}
            try {pick.signal.cancel();pick.input?.close()} catch (_: Exception) {}
        },15,TimeUnit.SECONDS)
        worker.execute {
            var bytes: ByteArray? = null
            try {
                if (pick.stopped.get()) throw IllegalStateException()
                val mime = resolver.getType(uri)
                if (mime != null && mime != "image/jpeg" && mime != "image/png") throw IllegalStateException()
                resolver.openAssetFileDescriptor(uri,"r",pick.signal)?.use { descriptor ->
                    descriptor.createInputStream().use { stream ->
                        pick.input = stream
                        bytes = ProgressPhotoPickPolicy.readBounded(stream) {pick.stopped.get()}
                    }
                } ?: throw IllegalStateException()
            } catch (_: Exception) {bytes?.let {Arrays.fill(it,0.toByte())};bytes = null}
            finally {pick.input = null;timeout.cancel(false)}
            val delivery = bytes
            main.post {
                pick.reading = false
                if (operation === pick) operation = null
                complete(pick,false,delivery)
            }
        }
        return true
    }
    override fun onAttachedToActivity(binding: ActivityPluginBinding) {this.binding = binding;binding.addActivityResultListener(this)}
    private fun detachActivity() {operation?.let {cancel(it)};binding?.removeActivityResultListener(this);binding = null}
    override fun onDetachedFromActivityForConfigChanges() = detachActivity()
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivity() = detachActivity()
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        detachActivity();channel?.setMethodCallHandler(null);channel = null
        worker.shutdownNow();watchdog.shutdown()
    }
}
