package com.zarz.mornye

import android.os.Handler
import android.os.Looper
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class NativeQueueCancelReceiverTest {
    @Test
    fun notificationDeliversTheOriginalRunWhileTheMainThreadIsBlocked() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val received = LinkedBlockingQueue<String>()
        val receiver = NativeQueueCancelReceiver(context) { received.offer(it) }
        val blocked = CountDownLatch(1)
        val release = CountDownLatch(1)
        receiver.register()
        try {
            val previous = receiver.button("previous")
            val current = receiver.button("current")
            assertNotEquals(previous, current)
            Handler(Looper.getMainLooper()).post {
                blocked.countDown()
                release.await(4, TimeUnit.SECONDS)
            }
            assertTrue(blocked.await(2, TimeUnit.SECONDS))
            previous.send()
            assertEquals("previous", received.poll(1, TimeUnit.SECONDS))
            current.send()
            assertEquals("current", received.poll(1, TimeUnit.SECONDS))
        } finally {
            release.countDown()
            receiver.close()
        }
    }
}
