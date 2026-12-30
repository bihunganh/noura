package com.example.noura

// No audio or per-frame measurements are retained. Never infer words from energy.
internal class DraftInputSignal {
    private var received = false
    private var nonzero = false
    private var voiced = 0
    private var quiet = 0
    private var countInWindow = 0
    private var power = 0.0
    var level = 0.0
        private set
    // 1.2 seconds of quiet after at least 300 ms of audible speech.
    // Bound by sample count rather than thread scheduling.
    val settled get() = voiced >= 3 && quiet >= 12
    fun observe(samples: ShortArray, count: Int) {
        require(count in 0..samples.size)
        if (count > 0) received = true
        for (index in 0 until count) {
            val v = samples[index].toDouble()
            if (v != 0.0) nonzero = true
            power += v * v
            if (++countInWindow == 1600) {
                val rms = kotlin.math.sqrt(power / countInWindow)
                level = (kotlin.math.ln(1.0 + rms / 50.0) / 5.0).coerceIn(0.0, 1.0)
                if (rms >= 280) voiced++
                quiet = if (rms < 125) quiet + 1 else 0
                countInWindow = 0
                power = 0.0
            }
        }
    }
    fun failure(): String? = when {
        !received -> "mic_no_frames"
        !nonzero -> "mic_silent"
        else -> null
    }
}

// Canonical mono 16 kHz PCM16 WAV, no metadata. Fixed allocation, bounded
// even if the recorder returns partial reads. Caller clears the returned copy.
internal class DraftWave {
    private val bytes = java.nio.ByteBuffer.allocate(44 + 20 * 32000)
        .order(java.nio.ByteOrder.LITTLE_ENDIAN)
        .apply { position(44) }

    fun append(frame: ShortArray, n: Int) {
        require(n in 1..minOf(frame.size, bytes.remaining() / 2))
        for (i in 0 until n) bytes.putShort(frame[i])
    }

    fun export(): ByteArray? {
        val size = bytes.position()
        if (size < 8044) return null
        bytes.putInt(0, 0x46464952) // RIFF
        bytes.putInt(4, size - 8)
        bytes.putInt(8, 0x45564157) // WAVE
        bytes.putInt(12, 0x20746d66) // fmt
        bytes.putInt(16, 16)
        bytes.putShort(20, 1)
        bytes.putShort(22, 1)
        bytes.putInt(24, 16000)
        bytes.putInt(28, 32000)
        bytes.putShort(32, 2)
        bytes.putShort(34, 16)
        bytes.putInt(36, 0x61746164) // data
        bytes.putInt(40, size - 44)
        return bytes.array().copyOf(size)
    }

    fun clear() {
        bytes.array().fill(0)
        bytes.position(44)
    }
}
