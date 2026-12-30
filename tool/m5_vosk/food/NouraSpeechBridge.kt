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

// Opt-in source for the NOURA DEV host only. No network or audio files.
typealias SelectedSpeech = VoskFoodBridge

class VoskFoodBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "noura/m5/speech")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var model: Model? = null // worker thread only
    private var waiting = false
    private var denied = false
    private var disposed = false
    private var pending: MethodChannel.Result? = null
    private var finishDraft: AtomicBoolean? = null
    private var run: AtomicBoolean? = null
    private val timeout = Runnable { finish("timeout") }

    init {
        check(activity.packageName in setOf("com.example.noura.assistantm6dev", "com.example.noura.assistantm5dev", "com.example.noura.m5voskfinal"))
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "cancel" -> { stop(); result.success(null) }
                "finishDraft" -> {
                    finishDraft?.set(true)
                    result.success(null)
                }
                "listen", "listenDraft", "captureDraftWav" -> {
                    val draft = call.method != "listen"
                    if (draft && activity.packageName != "com.example.noura.assistantm6dev") {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                    if (disposed || pending != null || waiting) result.error("busy", null, null)
                    else {
                        pending = result
                        try { request(draft, call.method == "captureDraftWav") } catch (_: Exception) { waiting = false; finish("unsupported") }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun request(draft: Boolean, captureWav: Boolean) {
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
        val done = if (draft) AtomicBoolean(false) else null
        val signal = if (draft) DraftInputSignal() else null
        finishDraft = done
        run = token
        main.postDelayed(timeout, if (draft) 34000L else 18000L)
        worker.execute {
            var error = "unsupported"
            var reply: Any? = null
            val wave = if (captureWav) DraftWave() else null
            try {
                // Cloud dictation captures original PCM, never a Vosk hypothesis.
                val engine = if (captureWav) null else model ?: loadModel(token).also { model = it }
                if (token.get()) {
                    val text = recognize(engine, token, done, signal, wave)
                    error = signal?.failure() ?: "no_result"
                    if (token.get() && signal?.failure() == null) {
                        reply = if (wave != null) wave.export() else text?.takeIf { it.isNotEmpty() }
                    }
                }
            } catch (_: SecurityException) {
                error = "permission"
            } catch (_: LinkageError) {
                error = "unsupported"
            } catch (_: Exception) {
                error = "no_result"
            } finally {
                wave?.clear()
            }
            main.post {
                try {
                    if (run === token && token.get()) {
                        if (reply == null) finish(error) else finish(null, reply)
                    }
                } finally {
                    // StandardMethodCodec has copied the result by this point.
                    (reply as? ByteArray)?.fill(0)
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
    private fun recognize(
        engine: Model?, token: AtomicBoolean, done: AtomicBoolean?,
        signal: DraftInputSignal?, wave: DraftWave?
    ): List<String>? {
        val rate = 16000
        val mono = AudioFormat.CHANNEL_IN_MONO
        val pcm = AudioFormat.ENCODING_PCM_16BIT
        val min = AudioRecord.getMinBufferSize(rate, mono, pcm)
        check(min > 0)
        val samples = ShortArray(1600)
        val words = FoodHypotheses()
        fun append(json: String) {
            val response = JSONObject(json)
            val alternatives = response.optJSONArray("alternatives")
            if (alternatives == null) {
                words.add(listOf(response.optString("text")))
                return
            }
            require(alternatives.length() in 0..3)
            words.add(List(alternatives.length()) { i ->
                alternatives.getJSONObject(i).getString("text")
            })
        }
        // Only the editable M6 draft uses continuous Vietnamese dictation.
        // The older food pilot retains its restricted decoder.
        val decoder = if (engine == null) null
            else if (done != null) Recognizer(engine, rate.toFloat())
            else Recognizer(engine, rate.toFloat(), org.json.JSONArray(FoodPhrases.vocabulary()).toString())
        try {
            decoder?.setMaxAlternatives(3)
            if (!token.get()) return null
            // Standard MIC for free dictation. Leave the pilot path unchanged.
            // One second of device buffering tolerates brief decoder stalls.
            val source = if (done != null) MediaRecorder.AudioSource.MIC
                else MediaRecorder.AudioSource.VOICE_RECOGNITION
            val audio = AudioRecord(source, rate, mono, pcm, maxOf(min, if (done != null) 32000 else 16000))
            var pipe: DraftDecoder? = null
            try {
                check(audio.state == AudioRecord.STATE_INITIALIZED && token.get())
                if (!token.get() || done?.get() == true) return null
                if (done != null && decoder != null) pipe = DraftDecoder(token::get) { frame ->
                    if (decoder.acceptWaveForm(frame, frame.size)) append(decoder.result)
                }
                audio.startRecording()
                check(audio.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                if (done != null) main.post {
                    if (run === token && token.get()) channel.invokeMethod("draftReady", null)
                }
                val seconds = if (done != null) 20 else 10
                val until = SystemClock.elapsedRealtime() + seconds * 1000L
                var budget = rate * seconds
                var nextLevel = 0L
                while (token.get() && done?.get() != true && budget > 0 && SystemClock.elapsedRealtime() < until) {
                    val n = audio.read(samples, 0, minOf(budget, samples.size), AudioRecord.READ_NON_BLOCKING)
                    check(n >= 0)
                    if (n == 0) { Thread.sleep(15); continue }
                    signal?.observe(samples, n)
                    budget -= n
                    if (done != null) {
                        if (wave != null) wave.append(samples, n)
                        else checkNotNull(pipe).submit(samples, n)
                        if (signal != null && SystemClock.elapsedRealtime() >= nextLevel) {
                            nextLevel = SystemClock.elapsedRealtime() + 100
                            val value = signal.level
                            main.post {
                                if (run === token && token.get() && !done.get()) channel.invokeMethod("draftLevel", value)
                            }
                        }
                        if (signal?.settled == true) break
                    } else if (decoder != null && decoder.acceptWaveForm(samples, n)) {
                        append(decoder.result)
                        if (words.complete()) break
                    }
                }
            } finally {
                try {
                    if (audio.recordingState == AudioRecord.RECORDSTATE_RECORDING) audio.stop()
                    if (done != null) main.post {
                        if (run === token && token.get()) channel.invokeMethod("draftProcessing", null)
                    }
                } finally {
                    try {
                        audio.release()
                    } finally {
                        samples.fill(0)
                        pipe?.finish()
                    }
                }
            }
            if (!token.get() || decoder == null) return null
            append(decoder.finalResult)
            return words.choices()
        } finally {
            decoder?.close()
        }
    }

    fun permission(code: Int, grant: IntArray) {
        if (code != 5701 || !waiting) return
        waiting = false
        denied = grant.singleOrNull() != PackageManager.PERMISSION_GRANTED
        finish(if (denied) "permission" else "granted")
    }

    private fun finish(error: String?, reply: Any? = null) {
        run?.set(false)
        finishDraft = null
        run = null
        main.removeCallbacks(timeout)
        val result = pending ?: return
        pending = null
        if (error == null) result.success(reply) else result.error(error, null, null)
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
