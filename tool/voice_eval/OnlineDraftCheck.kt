package com.example.noura

// Run with M6 DraftAudio.kt on a desktop JVM. Synthetic frames only.
fun main() {
    val meter = DraftInputSignal()
    val silent = ShortArray(1600)
    check(meter.failure() == "mic_no_frames")
    repeat(25) { meter.observe(silent, silent.size) }
    check(meter.failure() == "mic_silent" && !meter.settled)
    val voice = ShortArray(1600) { if (it % 2 == 0) 512 else -512 }
    repeat(6) { meter.observe(voice, 800) }
    check(meter.failure() == null && meter.level > 0)
    repeat(11) { meter.observe(silent, silent.size) }
    check(!meter.settled)
    meter.observe(silent, silent.size)
    check(meter.settled)
    val wav = DraftWave()
    repeat(2) { wav.append(voice, 1600) }
    wav.append(voice, 799)
    check(wav.export() == null)
    wav.append(voice, 1)
    val first = checkNotNull(wav.export())
    check(first.size == 8044)
    val b = java.nio.ByteBuffer.wrap(first).order(java.nio.ByteOrder.LITTLE_ENDIAN)
    check(b.getInt(0) == 0x46464952 && b.getInt(8) == 0x45564157)
    check(b.getShort(22).toInt() == 1 && b.getInt(24) == 16000)
    check(b.getShort(34).toInt() == 16 && b.getInt(40) == 8000)
    check(b.getShort(44).toInt() == 512 && b.getShort(46).toInt() == -512)
    first.fill(0)
    wav.clear()
    check(wav.export() == null)
    repeat(200) { wav.append(silent, 1600) }
    check(runCatching { wav.append(voice, 1) }.isFailure)
    val last = checkNotNull(wav.export())
    check(last.size == 640044 && (44 until last.size).all { last[it].toInt() == 0 })
    wav.clear()
    check(wav.export() == null)
    println("OK: signal, silence, auto-stop, partial PCM, WAV header, bounds, reuse")
}
