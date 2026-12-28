@file:OptIn(UnstableApi::class)

package com.zarz.mornye

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.AudioProcessor.StreamMetadata
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import com.mornye.backend.UsbResampler
import java.nio.ByteBuffer

/** Use the existing PCM converter only for a song the normal player refused. */
internal class MixerRateProcessor(private val tuning: Media3Tuning) : BaseAudioProcessor() {
    private var converter: UsbResampler? = null
    private var input = ByteArray(0)
    private var tail: ByteArray? = null

    override fun onConfigure(input: AudioFormat): AudioFormat {
        if (!tuning.compatibility || input.encoding != C.ENCODING_PCM_16BIT ||
            input.channelCount !in 1..2 || input.sampleRate !in 48001..768000
        ) return AudioFormat.NOT_SET
        // Bound the filter ratios, even for a file with a bogus sample rate.
        val rate = when {
            input.sampleRate % 44100 == 0 -> 44100
            input.sampleRate % 48000 == 0 || input.sampleRate == 64000 -> 48000
            else -> return AudioFormat.NOT_SET
        }
        return AudioFormat(rate, input.channelCount, input.encoding)
    }

    override fun onFlush(streamMetadata: StreamMetadata) {
        // Configuration can run while the previous song is still draining.
        // Only flush commits the format and discards pre-seek samples.
        clear()
        if (outputAudioFormat == AudioFormat.NOT_SET) return
        converter = UsbResampler.create(
            inputAudioFormat.sampleRate.toUInt(), outputAudioFormat.sampleRate.toUInt(),
            inputAudioFormat.channelCount.toUByte(), 2u, 16u, false, false,
        )
    }

    override fun queueInput(buffer: ByteBuffer) {
        if (!buffer.hasRemaining()) return
        if (input.size != buffer.remaining()) input = ByteArray(buffer.remaining())
        buffer.get(input)
        val data = checkNotNull(converter).process(input)
        if (data.isNotEmpty()) replaceOutputBuffer(data.size).put(data).flip()
    }

    override fun onQueueEndOfStream() {
        tail = converter?.finish()?.takeIf { it.isNotEmpty() }
    }

    override fun getOutput(): ByteBuffer {
        // Drain any last pending block before reusing its output buffer.
        if (!hasPendingOutput()) tail?.let {
            replaceOutputBuffer(it.size).put(it).flip()
            tail = null
        }
        return super.getOutput()
    }

    override fun isEnded() = tail == null && super.isEnded()

    private fun clear() {
        converter?.destroy()
        converter = null
        tail = null
    }

    override fun onReset() {
        clear()
        input = ByteArray(0)
    }
}
