package com.example.noura

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import org.vosk.LogLevel
import org.vosk.LibVosk
import org.vosk.Model
import org.vosk.Recognizer
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

// Only compiled into the isolated 7102 probe. No network or audio files.
class NouraSpeechBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "noura/m5/speech")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var model: Model? = null // worker thread only
    private var waiting = false
    private var denied = false
    private var disposed = false
    private var pending: MethodChannel.Result? = null
    private var run: AtomicBoolean? = null
    private val timeout = Runnable { finish("timeout") }

    init {
        check(activity.packageName == "com.example.noura.m5voskcheck")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "cancel" -> { stop(); result.success(null) }
                "listen" -> {
                    if (disposed || pending != null || waiting) result.error("busy", null, null)
                    else {
                        pending = result
                        try { request() } catch (_: Exception) { waiting = false; finish("unsupported") }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun request() {
        if (!activity.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE)) {
            finish("unsupported")
            return
        }
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            if (denied) { finish("permission"); return }
            waiting = true
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 5701)
            return
        }
        val token = AtomicBoolean(true)
        run = token
        main.postDelayed(timeout, 18000)
        worker.execute {
            var error = "unsupported"
            var text: String? = null
            try {
                val engine = model ?: loadModel(token).also { model = it }
                if (token.get()) {
                    text = recognize(engine, token)
                    error = "no_result"
                }
            } catch (_: SecurityException) {
                error = "permission"
            } catch (_: LinkageError) {
                error = "unsupported"
            } catch (_: Exception) {
                error = "no_result"
            }
            main.post {
                if (run === token && token.get()) {
                    if (text.isNullOrBlank() || text.length > 500) finish(error)
                    else finish(null, text)
                }
            }
        }
    }

    // The APK contains only the pinned model. Recreate the model files in
    // private storage on first use per process, before opening the microphone.
    private fun loadModel(token: AtomicBoolean): Model {
        LibVosk.setLogLevel(LogLevel.WARNINGS)
        val dir = File(activity.noBackupFilesDir, "vn04")
        fun unpack(path: String) {
            check(token.get())
            val dst = File(dir, path)
            val entries = activity.assets.list(if (path.isEmpty()) "vn04" else "vn04/" + path) ?: error("model")
            if (entries.isEmpty()) {
                activity.assets.open("vn04/" + path).use { input ->
                    dst.outputStream().use { input.copyTo(it) }
                }
            } else {
                check(dst.isDirectory || dst.mkdirs())
                entries.forEach { unpack(if (path.isEmpty()) it else path + "/" + it) }
            }
        }
        unpack("")
        check(token.get())
        return Model(dir.absolutePath)
    }

    @Suppress("MissingPermission")
    private fun recognize(engine: Model, token: AtomicBoolean): String? {
        val rate = 16000
        val mono = AudioFormat.CHANNEL_IN_MONO
        val pcm = AudioFormat.ENCODING_PCM_16BIT
        val min = AudioRecord.getMinBufferSize(rate, mono, pcm)
        check(min > 0)
        val samples = ShortArray(1600)
        val words = StringBuilder()
        fun append(json: String) {
            val phrase = JSONObject(json).optString("text").trim()
            if (phrase.isNotEmpty()) {
                if (words.isNotEmpty()) words.append(' ')
                words.append(phrase)
            }
        }
        val decoder = Recognizer(engine, rate.toFloat())
        try {
            if (!token.get()) return null
            val audio = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, mono, pcm, maxOf(min, 16000))
            try {
                check(audio.state == AudioRecord.STATE_INITIALIZED && token.get())
                audio.startRecording()
                check(audio.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                val until = SystemClock.elapsedRealtime() + 10000
                while (token.get() && SystemClock.elapsedRealtime() < until) {
                    val n = audio.read(samples, 0, samples.size, AudioRecord.READ_NON_BLOCKING)
                    check(n >= 0)
                    if (n == 0) { Thread.sleep(15); continue }
                    if (decoder.acceptWaveForm(samples, n)) {
                        append(decoder.result)
                        if (words.isNotEmpty()) break
                    }
                }
            } finally {
                try {
                    if (audio.recordingState == AudioRecord.RECORDSTATE_RECORDING) audio.stop()
                } finally {
                    audio.release()
                    samples.fill(0)
                }
            }
            if (!token.get()) return null
            append(decoder.finalResult)
            return words.toString().trim()
        } finally {
            decoder.close()
        }
    }

    fun permission(code: Int, grant: IntArray) {
        if (code != 5701 || !waiting) return
        waiting = false
        denied = grant.singleOrNull() != PackageManager.PERMISSION_GRANTED
        finish(if (denied) "permission" else "granted")
    }

    private fun finish(error: String?, text: String? = null) {
        run?.set(false)
        run = null
        main.removeCallbacks(timeout)
        val result = pending ?: return
        pending = null
        if (error == null) result.success(text) else result.error(error, null, null)
    }

    fun stop() = finish("cancelled")
    fun dispose() {
        if (disposed) return
        disposed = true
        stop()
        channel.setMethodCallHandler(null)
        worker.execute { model?.close(); model = null }
        worker.shutdown()
    }
}
