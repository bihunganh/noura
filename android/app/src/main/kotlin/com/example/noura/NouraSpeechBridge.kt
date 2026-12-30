package com.example.noura

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

// Only constructed by the isolated M5 debug variant. No general recognizer,
// language download, audio file, continuous recording or cloud fallback.
class NouraSpeechBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "noura/m5/speech")
    private val handler = Handler(Looper.getMainLooper())
    private var reply: MethodChannel.Result? = null
    private var recognizer: SpeechRecognizer? = null
    private var waitingForPermission = false
    private var denied = false
    private val timeout = Runnable { finish("timeout") }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "cancel" -> { finish("cancelled"); result.success(null) }
                "listen" -> {
                    if (reply != null || waitingForPermission) result.error("busy", null, null)
                    else {
                        reply = result
                        try { request() } catch (_: Exception) { finish("unsupported") }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun request() {
        if (Build.VERSION.SDK_INT < 33 ||
            !activity.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE) ||
            !SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)) {
            finish("unsupported")
            return
        }
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            if (denied) { finish("permission"); return }
            waitingForPermission = true
            try { activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 5701) }
            catch (_: Exception) { waitingForPermission = false; finish("permission") }
            return
        }
        val r = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
        recognizer = r
        handler.postDelayed(timeout, 15000)
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "vi-VN")
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        }
        r.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onPartialResults(partialResults: Bundle?) {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
            override fun onError(error: Int) {
                if (recognizer === r) finish(if (error == SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS) "permission" else "no_result")
            }
            override fun onResults(results: Bundle?) {
                if (recognizer !== r) return
                val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim()
                if (text.isNullOrEmpty() || text.length > 500) finish("no_result") else finish(null, text)
            }
        })
        r.checkRecognitionSupport(intent, activity.mainExecutor, object : RecognitionSupportCallback {
            override fun onSupportResult(support: RecognitionSupport) {
                if (recognizer !== r) return
                if (support.installedOnDeviceLanguages.none { it.equals("vi-VN", true) }) {
                    finish("language"); return
                }
                try { r.startListening(intent) } catch (_: Exception) { finish("unsupported") }
            }
            override fun onError(error: Int) {
                if (recognizer === r) finish("language")
            }
        })
    }

    fun permission(code: Int, grant: IntArray) {
        if (code != 5701 || !waitingForPermission) return
        waitingForPermission = false
        denied = grant.singleOrNull() != PackageManager.PERMISSION_GRANTED
        // Never start the mic implicitly when returning from a system dialog.
        finish(if (denied) "permission" else "granted")
    }

    private fun finish(error: String?, text: String? = null) {
        val result = reply ?: return
        reply = null
        handler.removeCallbacks(timeout)
        val old = recognizer
        recognizer = null
        runCatching { old?.cancel() }
        runCatching { old?.destroy() }
        if (error == null) result.success(text) else result.error(error, null, null)
    }

    fun stop() = finish("cancelled")
    fun dispose() { stop(); channel.setMethodCallHandler(null) }
}
