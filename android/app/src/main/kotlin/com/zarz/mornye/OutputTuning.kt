package com.zarz.mornye

/** The values a user set by hand for the native outputs. Zero, "auto" and a missing map leave them to the app. */
internal class OutputTuning(private val values: Map<*, *>?) {
    /** The smallest word written to a USB DAC; songs are padded, never cut. */
    val usbBits get() = number("usbBits")
    val usbBufferMs get() = number("usbBufferMs")
    val usbQueueMs get() = number("usbQueueMs")
    val usbTransferMs get() = number("usbTransferMs")
    val gentleFilter get() = values?.get("usbGentleFilter") == true

    /** Android's mixer instead of the device alone. */
    val shared get() = values?.get("aaudioSharing") == "shared"

    /** Oboe's numbers for the performance modes. Exclusive streams exist only as low latency. */
    val performance get() = when (values?.get("aaudioPerformance").takeIf { shared }) {
        "none" -> 10
        "powerSaving" -> 11
        else -> 12
    }

    /** Oboe's numbers for the sample formats; 0 takes the smallest that holds the song. */
    val format get() = when (values?.get("aaudioFormat")) {
        "pcm16" -> 1
        "float32" -> 2
        "pcm24" -> 3
        "pcm32" -> 4
        else -> 0
    }

    /** The device buffer in bursts. */
    val bursts get() = number("aaudioBursts")

    private fun number(key: String) = ((values?.get(key) as? Number)?.toInt() ?: 0).coerceAtLeast(0)
}
