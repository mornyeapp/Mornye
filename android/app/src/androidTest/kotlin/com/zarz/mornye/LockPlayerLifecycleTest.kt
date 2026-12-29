package com.zarz.mornye

import android.content.Intent
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LockPlayerLifecycleTest {
    @Test
    fun unlockingDoesNotSendTaskRemovalToRunningServices() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val activity = instrumentation.startActivitySync(
            Intent(context, LockPlayerActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        ) as LockPlayerActivity

        // Android broadcasts task removal to the package's started services.
        // Link reports it without needing audio, a network peer or a real DAC.
        val ready = CountDownLatch(1)
        val ended = CountDownLatch(1)
        val host = LinkConnectionService.Host("Lock test", ready::countDown, ended::countDown)
        try {
            instrumentation.runOnMainSync { LinkConnectionService.startHosting(context, host) }
            assertTrue("Service did not start", ready.await(5, TimeUnit.SECONDS))
            instrumentation.runOnMainSync {
                activity.leave()
                activity.leave() // A keyguard callback may follow USER_PRESENT.
                assertTrue(activity.isFinishing)
            }
            instrumentation.waitForIdleSync()
            assertFalse("Unlock removed a task", ended.await(1, TimeUnit.SECONDS))
        } finally {
            instrumentation.runOnMainSync {
                LinkConnectionService.stopHosting(context, host)
                if (!activity.isFinishing && !activity.isDestroyed) activity.finish()
            }
        }
    }
}
