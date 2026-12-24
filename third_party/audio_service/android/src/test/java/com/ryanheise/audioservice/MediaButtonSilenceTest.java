package com.ryanheise.audioservice;

import android.media.AudioFormat;

import org.junit.Test;

import static org.junit.Assert.assertEquals;

public class MediaButtonSilenceTest {
    @Test
    public void claimingMediaButtonsHasZeroAmplitudeForEveryFrame() {
        assertEquals(AudioFormat.ENCODING_PCM_8BIT, MediaButtonSilence.ENCODING);
        byte[] samples = MediaButtonSilence.samples();
        assertEquals(2048, samples.length);
        for (byte sample : samples) {
            assertEquals(0, (sample & 0xff) - 128);
        }
    }
}
