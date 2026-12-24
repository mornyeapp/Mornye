package com.ryanheise.audioservice;

import android.content.pm.ServiceInfo;

final class PlaybackServiceType {
    static int forDirectUsb(boolean active) {
        return ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                | (active ? ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE : 0);
    }
}
