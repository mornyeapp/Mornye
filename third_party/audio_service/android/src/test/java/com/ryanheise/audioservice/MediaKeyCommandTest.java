package com.ryanheise.audioservice;

import android.view.KeyEvent;

import org.junit.Test;

import static org.junit.Assert.assertEquals;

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
}
