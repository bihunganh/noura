package com.example.noura

// Speech hints only. Nothing here may supply a catalog ID, quantity or implicit meal.
internal object FoodPhrases {
    fun vocabulary(): List<String> {
        val phrases = linkedSetOf<String>()
        val digits = listOf("một","hai","ba","bốn","năm","sáu","bảy","tám","chín")
        val tens = digits.drop(1).map { "$it mươi" } + "mười"
        val prefixes = digits + "mười"
        val verbs = listOf("thêm","ghi","nhập")
        val foods = listOf(
            "cơm", "cơm trắng", "cơm gạo trắng", "cơm gạo trắng nấu chín",
            "cơm gạo trắng hạt dài", "ức gà", "ức gà sống", "ức gà nướng chín",
            "trứng gà", "trứng gà luộc", "trứng gà luộc chín", "chuối", "chuối chín", "dầu ô liu",
            "phở bò", "bánh mì", "bún bò", "thịt bò", "sữa", "rau", "cá", "nước"
        )
        for (verb in verbs) {
            for (d in prefixes) phrases.add("$verb $d")
            for (f in foods) phrases.add("$verb $f")
        }
        for (d in digits) {
            phrases.add("$d trăm")
            phrases.add("trăm $d")
            phrases.add("trăm linh $d")
            phrases.add("trăm lẻ $d")
        }
        for (t in tens) {
            phrases.add("trăm $t")
            for (d in digits) {
                val last = when {
                    d == "năm" -> "lăm"
                    d == "một" && t != "mười" -> "mốt"
                    else -> d
                }
                phrases.add("$t $last")
            }
        }
        for (unit in listOf("gam","gram")) {
            for (n in digits + listOf("trăm","mươi","mười","mốt","lăm")) phrases.add("$n $unit")
            for (f in foods) {
                phrases.add("$unit $f vào bữa")
                phrases.add("$unit $f bữa")
            }
        }
        for (m in digits + listOf("phụ","sáng","trưa","tối")) {
            for (day in listOf("hôm nay","hôm qua","ngày mai")) {
                phrases.add("vào bữa $m $day")
                if (m in digits) phrases.add("bữa số $m $day")
            }
        }
        // Preserve invalid requests and unknown speech as alternatives to a valid command.
        phrases.addAll(listOf(
            "một bát cơm","một chén cơm","một đĩa cơm","một tô phở","một quả",
            "ki lô gam","mi li lít","một lạng","không muối","không xương","gà bỏ da",
            "không","hủy","xóa","không ghi","đừng thêm","và","với","hoặc",
            "tôi muốn cái đó","[unk]","phẩy","rưỡi","nghìn","ngàn","không thêm"
        ))
        return phrases.toList()
    }
}

// Do not fabricate hypotheses across pauses. Offer full alternatives only
// for one speech segment. With multiple segments retain only the top path.
internal class FoodHypotheses {
    private var lines = emptyList<String>()
    fun add(raw: List<String>) {
        require(raw.size <= 3)
        val phrases = raw.map { it.trim() }.distinct()
        if (phrases.isEmpty() || phrases.first().isEmpty()) return
        require(phrases.all { it.length <= 500 })
        lines = if (lines.isEmpty()) phrases.filter { it.isNotEmpty() }
                else listOf(lines.first() + " " + phrases.first())
        require(lines.all { it.length <= 500 })
    }
    fun complete(): Boolean {
        val first = lines.firstOrNull() ?: return false
        return first.endsWith("hôm nay") || first.endsWith("hôm qua") || first.endsWith("ngày mai")
    }
    fun choices(): List<String> = lines
}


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
    // Two seconds of quiet after at least 300 ms of audible speech.
    // Bound by sample count rather than thread scheduling.
    val settled get() = voiced >= 3 && quiet >= 20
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

// Keep the microphone reader independent of slow native recognition. At most
// twenty seconds of mono 16 kHz PCM are accepted, in memory only. A full queue
// fails the whole draft instead of publishing a truncated result.
internal class DraftDecoder(
    private val active: () -> Boolean,
    decode: (ShortArray) -> Unit
) {
    private val end = ShortArray(0)
    private val frames = java.util.concurrent.ArrayBlockingQueue<ShortArray>(1025)
    private var remaining = 320000
    private val task = java.util.concurrent.FutureTask<Unit> {
        while (true) {
            val frame = frames.take()
            if (frame === end) break
            try {
                if (active()) decode(frame)
            } finally {
                frame.fill(0)
            }
        }
    }
    init {
        Thread(task, "NouraDraftDecoder").start()
    }

    fun submit(source: ShortArray, size: Int) {
        check(!task.isDone && size in 1..minOf(source.size, remaining))
        val chunk = source.copyOf(size)
        if (frames.remainingCapacity() <= 1 || !frames.offer(chunk)) {
            chunk.fill(0)
            error("Decoder backlog")
        }
        remaining -= size
    }

    // Called once after stopping the mic and before finalResult or close.
    fun finish() {
        check(frames.offer(end))
        var interrupted = false
        try {
            while (true) {
                try {
                    task.get()
                    return
                } catch (_: InterruptedException) {
                    interrupted = true
                }
            }
        } finally {
            while (true) (frames.poll() ?: break).fill(0)
            if (interrupted) Thread.currentThread().interrupt()
        }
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
