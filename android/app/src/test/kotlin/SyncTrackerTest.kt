package com.dreacotdigital.cryptopower_flutter

import org.junit.Assert.*
import org.junit.Test

class SyncTrackerTest {
    private val tracker = SyncTracker()
    private fun observe(id: Int, state: String, method: String = "walletActivity") {
        tracker.observe("""{"method":"$method","params":{"walletId":$id}}""", """{"result":{$state}}""")
    }

    private val active = """"autoSync":true,"syncing":true,"peers":2"""
    private val idle = """{"result":{"autoSync":true,"syncing":false}}"""

    @Test fun backgroundUpdatesUntilLastWalletCompletes() {
        observe(1, "$active,\"syncProgressUnits\":9250,\"syncRemainingSeconds\":90")
        assertEquals("9% complete · 2 min remaining", tracker.progress?.text)
        observe(2, "$active,\"syncProgressUnits\":50000,\"syncRemainingSeconds\":130")
        assertEquals(29625, tracker.progress?.units)
        assertEquals("29% complete · 3 min remaining", tracker.progress?.text)
        tracker.poll {
            if (it.contains("\"walletId\":1")) """{"result":{"synced":true}}"""
            else """{"result":{$active,"syncProgressUnits":60000}}"""
        }
        assertEquals(80000, tracker.progress?.units)
        tracker.poll { """{"result":{"synced":true}}""" }
        assertNull(tracker.progress)
    }

    @Test fun manualEnableStopAndRescan() {
        observe(3, """"autoSync":true""", "setWalletAutoSync")
        assertEquals("Connecting to peers…", tracker.progress?.text)
        tracker.poll { """{"result":{$active,"syncProgressUnits":100000}}""" }
        assertEquals(99999, tracker.progress?.units)
        observe(3, """"autoSync":false""", "setWalletAutoSync")
        tracker.poll { fail("stopped wallet polled"); "" }
        assertNull(tracker.progress)
        observe(3, "", "startRescan")
        assertNotNull(tracker.progress)
        observe(3, """"synced":true,"rescanning":true,"syncProgressUnits":42000""")
        assertEquals(42000, tracker.progress?.units)
        observe(3, "", "cancelRescan")
        assertNull(tracker.progress)
    }

    @Test fun retryOnlyKnownAutomaticSyncAndStopOnLockedDiscovery() {
        observe(3, active)
        var retries = 0
        repeat(8) {
            tracker.poll { request ->
                if (request.contains("resumeSync")) retries++
                idle
            }
        }
        assertEquals(2, retries)
        assertNull(tracker.progress)
        observe(3, active)
        tracker.poll { """{"result":{"autoSync":true,"discoveryPasswordRequired":true}}""" }
        assertNull(tracker.progress)
    }

    @Test fun failedAndUnrelatedCallsDoNotChangeProgress() {
        observe(3, "$active,\"syncProgressUnits\":32000")
        tracker.observe("""{"method":"deleteWallet","params":{"walletId":3}}""", """{"error":"busy"}""")
        observe(3, "", "other")
        tracker.poll { throw IllegalStateException() }
        assertEquals(32000, tracker.progress?.units)
        observe(3, "", "deleteWallet")
        assertNull(tracker.progress)
    }
}
