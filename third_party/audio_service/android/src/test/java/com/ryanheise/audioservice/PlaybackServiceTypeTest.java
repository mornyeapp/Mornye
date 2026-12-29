package com.ryanheise.audioservice;

import android.content.pm.ServiceInfo;

import org.junit.Test;

import static org.junit.Assert.assertEquals;

public class PlaybackServiceTypeTest {
    @Test
    public void directUsbAddsDeviceAccessToMediaPlayback() {
        assertEquals(ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                        | ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
                PlaybackServiceType.forDirectUsb(true));
    }

    @Test
    public void ordinaryPlaybackOnlyUsesMediaPlayback() {
        assertEquals(ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                PlaybackServiceType.forDirectUsb(false));
    }
}
