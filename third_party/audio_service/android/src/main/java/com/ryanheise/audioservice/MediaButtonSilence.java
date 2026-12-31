package com.ryanheise.audioservice;

import android.media.AudioFormat;

final class MediaButtonSilence {
    static final int SAMPLE_RATE = 44100;
    static final int CHANNELS = AudioFormat.CHANNEL_OUT_STEREO;
    static final int ENCODING = AudioFormat.ENCODING_PCM_16BIT;

    static byte[] samples() {
        // Keep both ears on the same stereo route as the music. Preserve the
        // original 2048 frames of silence, now signed 16-bit left and right.
        return new byte[2048 * 2 * 2];
    }
}
