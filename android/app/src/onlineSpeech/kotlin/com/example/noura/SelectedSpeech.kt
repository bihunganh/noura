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
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

// Opt-in source for the NOURA DEV host only. No network or audio files.
class SelectedSpeech(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "noura/m5/speech")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var waiting = false
    private var disposed = false
    private var pending: MethodChannel.Result? = null
    private var finishDraft: AtomicBoolean? = null
    private var run: AtomicBoolean? = null
    private val timeout = Runnable { finish("timeout") }

    init {
        check(activity.packageName == "com.example.noura.assistantm6dev")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "cancel" -> { stop(); result.success(null) }
                "finishDraft" -> {
                    finishDraft?.set(true)
                    result.success(null)
                }
                "captureDraftWav" -> {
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
            waiting = true
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 5701)
            return
        }
        val token = AtomicBoolean(true)
        val done = AtomicBoolean(false)
        val signal = DraftInputSignal()
        finishDraft = done
        run = token
        main.postDelayed(timeout, 34000L)
        worker.execute {
            var error = "unsupported"
            var reply: ByteArray? = null
            val wave = DraftWave()
            try {
                if (token.get()) {
                    capture(token, done, signal, wave)
                    error = signal.failure() ?: "no_result"
                    if (token.get() && signal.failure() == null) reply = wave.export()
                }
            } catch (_: SecurityException) {
                error = "permission"
            } catch (_: LinkageError) {
                error = "unsupported"
            } catch (_: Exception) {
                error = "no_result"
            } finally {
                wave.clear()
            }
            main.post {
                try {
                    if (run === token && token.get()) {
                        if (reply == null) finish(error) else finish(null, reply)
                    }
                } finally {
                    // StandardMethodCodec has copied the result by this point.
                    reply?.fill(0)
                }
            }
        }
    }

    @Suppress("MissingPermission")
    private fun capture(
        token: AtomicBoolean, done: AtomicBoolean, signal: DraftInputSignal, wave: DraftWave
    ) {
        val rate = 16000
        val mono = AudioFormat.CHANNEL_IN_MONO
        val pcm = AudioFormat.ENCODING_PCM_16BIT
        val min = AudioRecord.getMinBufferSize(rate, mono, pcm)
        check(min > 0)
        val samples = ShortArray(1600)
        val audio = AudioRecord(MediaRecorder.AudioSource.MIC, rate, mono, pcm, maxOf(min, 32000))
        try {
            check(audio.state == AudioRecord.STATE_INITIALIZED)
            if (!token.get() || done.get()) return
            audio.startRecording()
            check(audio.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            main.post {
                if (run === token && token.get()) channel.invokeMethod("draftReady", null)
            }
            val until = SystemClock.elapsedRealtime() + 20000L
            var budget = rate * 20
            var nextLevel = 0L
            while (token.get() && !done.get() && budget > 0 && SystemClock.elapsedRealtime() < until) {
                val n = audio.read(samples, 0, minOf(budget, samples.size), AudioRecord.READ_NON_BLOCKING)
                check(n >= 0)
                if (n == 0) { Thread.sleep(15); continue }
                signal.observe(samples, n)
                budget -= n
                wave.append(samples, n)
                if (SystemClock.elapsedRealtime() >= nextLevel) {
                    nextLevel = SystemClock.elapsedRealtime() + 100
                    val value = signal.level
                    main.post {
                        if (run === token && token.get() && !done.get()) channel.invokeMethod("draftLevel", value)
                    }
                }
                if (signal.settled) break
            }
        } finally {
            try {
                if (audio.recordingState == AudioRecord.RECORDSTATE_RECORDING) audio.stop()
            } finally {
                samples.fill(0)
                audio.release()
            }
        }
    }

    fun permission(code: Int, grant: IntArray) {
        if (code != 5701 || !waiting) return
        waiting = false
        if (disposed || pending == null) return
        if (grant.singleOrNull() != PackageManager.PERMISSION_GRANTED) {
            finish("permission")
        } else {
            try { request() } catch (_: Exception) { finish("unsupported") }
        }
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
        worker.shutdown()
    }
}
