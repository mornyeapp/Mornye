package com.ryanheise.audioservice;

import android.media.AudioFormat;

import java.util.Arrays;

final class MediaButtonSilence {
    static final int SAMPLE_RATE = 44100;
    static final int ENCODING = AudioFormat.ENCODING_PCM_8BIT;

    static byte[] samples() {
        // Android's 8-bit PCM is unsigned. Zero-filled bytes produce a
        // full-scale negative pulse just before playback starts.
        byte[] silence = new byte[2048];
        Arrays.fill(silence, (byte) 0x80);
        return silence;
    }
}
