package com.ryanheise.audioservice;

import android.media.AudioFormat;

import org.junit.Test;

import static org.junit.Assert.assertEquals;

public class MediaButtonSilenceTest {
    @Test
    public void claimingMediaButtonsHasZeroAmplitudeForEveryFrame() {
        assertEquals(AudioFormat.CHANNEL_OUT_STEREO, MediaButtonSilence.CHANNELS);
        assertEquals(AudioFormat.ENCODING_PCM_16BIT, MediaButtonSilence.ENCODING);
        byte[] samples = MediaButtonSilence.samples();
        assertEquals(2048 * 2 * 2, samples.length);
        for (byte sample : samples) {
            assertEquals(0, sample);
        }
    }
}
