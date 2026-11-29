package com.zarz.mornye

/** Reads only diagnostic fields from Android's tombstone protobuf, never memory dumps.
 * Schema: https://android.googlesource.com/platform/system/core/+/refs/heads/main/debuggerd/proto/tombstone.proto
 */
internal object NativeCrashTrace {
    fun decode(bytes: ByteArray): String {
        val tombstone = fields(bytes, setOf(5, 6, 10, 14, 15, 16))
        return buildString {
            appendLine("Android native crash (tombstone)")
            appendLine("pid: ${tombstone.number(5)}, crashed tid: ${tombstone.number(6)}")
            tombstone.blobs(10).firstOrNull()?.let {
                val signal = fields(it, setOf(1, 2, 3, 4, 8, 9))
                appendLine("Signal: ${signal.string(2)} (${signal.number(1)}), code: ${signal.string(4)} (${signal.number(3)})")
                if (signal.number(8) != 0L) {
                    appendLine("Fault address: 0x${signal.number(9).toULong().toString(16)}")
                }
            }
            tombstone.string(14).takeIf { it.isNotEmpty() }?.let { appendLine("Abort message: $it") }
            for (cause in tombstone.blobs(15)) {
                appendLine("Cause: ${fields(cause, setOf(1)).string(1)}")
            }
            val crashedTid = tombstone.number(6)
            val all = tombstone.blobs(16).mapNotNull { entry ->
                val thread = fields(fields(entry, setOf(2)).blobs(2).firstOrNull() ?: return@mapNotNull null, setOf(1, 2, 4, 7))
                CrashThread(
                    thread.number(1),
                    thread.string(2),
                    thread.blobs(7).map { it.toString(Charsets.UTF_8) },
                    thread.blobs(4).take(64).map { fields(it, setOf(1, 4, 5, 6, 8)) },
                )
            }
            // A crash inside a vendor or app library is often caused by the
            // thread that was calling into it, so those threads come next.
            val crashedIn = all.firstOrNull { it.tid == crashedTid }?.files().orEmpty().filter(::isOwnLibrary).toSet()
            val threads = all.sortedBy { thread ->
                when {
                    thread.tid == crashedTid -> 0
                    thread.files().any { it in crashedIn } -> 1
                    thread.tid == tombstone.number(5) || FLUTTER_THREAD.matches(thread.name) -> 2
                    else -> 3
                }
            }
            for (thread in threads.take(20)) {
                appendLine("\nThread ${thread.tid}: ${thread.name}")
                thread.notes.forEach(::appendLine)
                for ((index, frame) in thread.frames.withIndex()) {
                    appendLine("#$index pc ${frame.number(1).toULong().toString(16)} ${frame.string(6)} (${frame.string(4)}+${frame.number(5)}) (BuildId: ${frame.string(8)})")
                }
            }
            if (threads.isEmpty()) appendLine("Android did not provide thread backtraces in this trace.")
        }.take(128 * 1024)
    }

    // Flutter names its threads "1.raster", "1.ui", "1.io" and "1.platform".
    private val FLUTTER_THREAD = Regex("""\d+\.(raster|ui|io|platform)""")

    /** A library of the device vendor or the app, not one every thread runs through. */
    private fun isOwnLibrary(file: String): Boolean =
        file.startsWith("/") && !file.startsWith("/apex/") && !file.startsWith("/system/")

    private class CrashThread(val tid: Long, val name: String, val notes: List<String>, val frames: List<Fields>) {
        fun files(): List<String> = frames.map { it.string(6) }
    }

    private class Fields(val values: Map<Int, List<Any>>) {
        fun number(key: Int): Long = values[key]?.firstOrNull() as? Long ?: 0L
        fun blobs(key: Int): List<ByteArray> = values[key].orEmpty().filterIsInstance<ByteArray>()
        fun string(key: Int): String = blobs(key).firstOrNull()?.toString(Charsets.UTF_8).orEmpty()
    }

    private fun fields(bytes: ByteArray, wanted: Set<Int>): Fields {
        val values = mutableMapOf<Int, MutableList<Any>>()
        var offset = 0
        fun varint(): Long {
            var value = 0L
            for (shift in 0..63 step 7) {
                require(offset < bytes.size) { "Truncated tombstone" }
                val byte = bytes[offset++].toInt() and 255
                value = value or ((byte and 127).toLong() shl shift)
                if (byte and 128 == 0) return value
            }
            error("Invalid tombstone varint")
        }
        while (offset < bytes.size) {
            try {
                val tag = varint()
                val key = (tag ushr 3).toInt()
                require(key > 0) { "Invalid tombstone field" }
                var value: Any? = null
                when ((tag and 7).toInt()) {
                    0 -> value = varint()
                    1 -> offset += 8
                    2 -> {
                        val length = varint()
                        require(length >= 0 && length <= bytes.size - offset) { "Truncated tombstone field" }
                        if (key in wanted) value = bytes.copyOfRange(offset, offset + length.toInt())
                        offset += length.toInt()
                    }
                    5 -> offset += 4
                    else -> error("Unsupported tombstone wire type")
                }
                require(offset <= bytes.size) { "Truncated tombstone field" }
                if (key in wanted && value != null) values.getOrPut(key) { mutableListOf() }.add(value)
            } catch (_: IllegalArgumentException) {
                // A bounded read can end midway through an unrelated memory
                // dump. Keep complete diagnostic fields preceding that dump.
                break
            }
        }
        return Fields(values)
    }
}
