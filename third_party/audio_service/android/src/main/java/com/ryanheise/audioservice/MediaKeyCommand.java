package com.ryanheise.audioservice;

import android.view.KeyEvent;

/**
 * What a media key asks for. Bluetooth sends play and pause as two commands,
 * so neither may toggle: a phone that delivers one twice would undo it.
 */
enum MediaKeyCommand {
    play,
    pause,
    click;

    static MediaKeyCommand of(int keyCode) {
        switch (keyCode) {
        case KeyEvent.KEYCODE_MEDIA_PLAY:
            return play;
        case KeyEvent.KEYCODE_MEDIA_PAUSE:
            return pause;
        default:
            return click;
        }
    }
}
