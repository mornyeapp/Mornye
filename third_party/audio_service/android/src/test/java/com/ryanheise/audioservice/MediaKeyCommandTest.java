package com.ryanheise.audioservice;

import android.view.KeyEvent;

import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class MediaKeyCommandTest {
    @Test
    public void playAndPauseKeysNameTheirCommand() {
        // A toggle here would pause on a play command that arrives twice.
        assertEquals(MediaKeyCommand.play, MediaKeyCommand.of(KeyEvent.KEYCODE_MEDIA_PLAY));
        assertEquals(MediaKeyCommand.pause, MediaKeyCommand.of(KeyEvent.KEYCODE_MEDIA_PAUSE));
    }

    @Test
    public void oneButtonKeysStayClicks() {
        assertEquals(MediaKeyCommand.click, MediaKeyCommand.of(KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE));
        assertEquals(MediaKeyCommand.click, MediaKeyCommand.of(KeyEvent.KEYCODE_HEADSETHOOK));
        assertEquals(MediaKeyCommand.click, MediaKeyCommand.of(KeyEvent.KEYCODE_MEDIA_NEXT));
        assertEquals(MediaKeyCommand.click, MediaKeyCommand.of(KeyEvent.KEYCODE_MEDIA_PREVIOUS));
    }

    @Test
    public void aHeldPlayPauseKeyCountsOnce() {
        final int[] keys = {
            KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
            KeyEvent.KEYCODE_HEADSETHOOK,
            KeyEvent.KEYCODE_MEDIA_PLAY,
            KeyEvent.KEYCODE_MEDIA_PAUSE,
        };
        for (int key : keys) {
            assertFalse(MediaKeyCommand.isHeldRepeat(key, 0));
            assertTrue(MediaKeyCommand.isHeldRepeat(key, 1));
            assertTrue(MediaKeyCommand.isHeldRepeat(key, 40));
        }
    }

    @Test
    public void separatePressesAndSkipKeysAreNotHeldRepeats() {
        // Each press of a burst starts at zero, so double and triple presses stay.
        assertFalse(MediaKeyCommand.isHeldRepeat(KeyEvent.KEYCODE_HEADSETHOOK, 0));
        assertFalse(MediaKeyCommand.isHeldRepeat(KeyEvent.KEYCODE_MEDIA_NEXT, 3));
        assertFalse(MediaKeyCommand.isHeldRepeat(KeyEvent.KEYCODE_MEDIA_PREVIOUS, 3));
    }
}
