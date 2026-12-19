package com.example.noura

fun main() {
    val wave = DraftWave()
    wave.append(shortArrayOf(-512, 32767, -32768, 0, 999), 4)
    check(wave.export() == null)
    wave.append(ShortArray(3996), 3996)
    val wav = checkNotNull(wave.export())
    check(wav.size == 8044)
    val header = java.nio.ByteBuffer.wrap(wav).order(java.nio.ByteOrder.LITTLE_ENDIAN)
    check(String(wav, 0, 4) == "RIFF" && header.getInt(4) == wav.size - 8)
    check(String(wav, 8, 8) == "WAVEfmt " && header.getInt(16) == 16)
    check(header.getInt(20) == 65537 && header.getInt(24) == 16000)
    check(header.getInt(28) == 32000 && header.getInt(32) == 0x100002)
    check(String(wav, 36, 4) == "data" && header.getInt(40) == 8000)
    check(header.getShort(44).toInt() == -512 && header.getShort(46).toInt() == 32767)
    check(header.getShort(48).toInt() == -32768 && header.getShort(52).toInt() == 0)
    wave.append(ShortArray(316000), 316000)
    check(wave.export()?.size == 640044)
    check(runCatching { wave.append(shortArrayOf(0), 1) }.isFailure)
    wave.clear()
    check(wave.export() == null)
    check(runCatching { wave.append(shortArrayOf(0), 2) }.isFailure)

    // Simulate pressing Done with more frames queued behind a stalled decoder.
    for (cancel in listOf(false, true)) {
        val gate = java.util.concurrent.CountDownLatch(1)
        val entered = java.util.concurrent.CountDownLatch(1)
        val enabled = java.util.concurrent.atomic.AtomicBoolean(true)
        val seen = mutableListOf<Int>()
        val delivered = mutableListOf<ShortArray>()
        val pipe = DraftDecoder(enabled::get) { buffer ->
            entered.countDown()
            gate.await()
            delivered.add(buffer)
            seen.add(buffer.single().toInt())
        }
        try {
            pipe.submit(shortArrayOf(1), 1)
            check(entered.await(3, java.util.concurrent.TimeUnit.SECONDS))
            for (n in 2..100) {
                val data = shortArrayOf(n.toShort(), -1)
                pipe.submit(data, 1)
                data.fill(0)
            }
            if (cancel) enabled.set(false)
        } finally {
            gate.countDown()
            pipe.finish()
        }
        check(seen == if (cancel) listOf(1) else (1..100).toList())
        check(delivered.all { it.single().toInt() == 0 })
    }
    val meter = DraftInputSignal()
    repeat(23) { meter.observe(ShortArray(1600),1600) }
    check(!meter.settled && meter.level == 0.0)
    repeat(3) { meter.observe(ShortArray(1600) { 520 },1600) }
    check(meter.level > 0.0)
    repeat(19) { meter.observe(ShortArray(1600),1600) }
    check(!meter.settled)
    meter.observe(ShortArray(1600),1600)
    check(meter.settled)
    val limit = DraftDecoder({ true }) { }
    try {
        check(runCatching { limit.submit(ShortArray(320001), 320001) }.isFailure)
    } finally {
        limit.finish()
    }
    val broken = DraftDecoder({ true }) { error("decoder failed") }
    broken.submit(shortArrayOf(1), 1)
    check(runCatching { broken.finish() }.exceptionOrNull() is java.util.concurrent.ExecutionException)
    val signal = DraftInputSignal()
    val frame = shortArrayOf(0, 0, -512)
    signal.observe(frame, 0)
    check(signal.failure() == "mic_no_frames")
    signal.observe(frame, 2)
    check(signal.failure() == "mic_silent")
    signal.observe(frame, 3)
    frame.fill(0)
    signal.observe(frame, 3)
    check(signal.failure() == null)
    check(runCatching { signal.observe(frame, 4) }.isFailure)
    val grammar = FoodPhrases.vocabulary()
    check(grammar.size == grammar.toSet().size)
    check("[unk]" in grammar)
    check("gam cơm gạo trắng nấu chín vào bữa" in grammar)
    check("gram ức gà sống vào bữa" in grammar)
    check("vào bữa hai hôm nay" in grammar)
    check("vào bữa chín ngày mai" in grammar)
    check("không ghi" in grammar)
    check("trăm năm mươi" in grammar)
    check("gam phở bò bữa" in grammar)
    val first = FoodHypotheses()
    first.add(listOf("","not a fallback"))
    check(first.choices().isEmpty())
    first.add(listOf("thêm một trăm", "thêm hai trăm", "thêm hai trăm"))
    check(first.choices() == listOf("thêm một trăm", "thêm hai trăm"))
    check(!first.complete())
    first.add(listOf("gam cơm vào bữa hai hôm nay", "gam cơm vào bữa ba hôm nay"))
    check(first.choices() == listOf("thêm một trăm gam cơm vào bữa hai hôm nay"))
    check(first.complete())
    val second = FoodHypotheses()
    second.add(listOf("[unk]","b","c"))
    check(second.choices()==listOf("[unk]","b","c"))
    check(runCatching { second.add(listOf("a","b","c","d")) }.isFailure)
    check(runCatching { second.add(listOf("x".repeat(501))) }.isFailure)
    for (phrase in grammar) println(phrase)
}
