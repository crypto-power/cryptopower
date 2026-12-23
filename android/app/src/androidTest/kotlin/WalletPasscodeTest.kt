package com.dreacotdigital.cryptopower_flutter

import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.*
import org.junit.Test
import java.security.KeyStore
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class WalletPasscodeTest {
    @Test fun deviceKeystorePreservesCredentialAndThrottlesFailures() {
        val id = "test-" + UUID.randomUUID()
        val worker = Executors.newSingleThreadExecutor()
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val prefs = context.getSharedPreferences("$id-access-v1", 0)
        try {
            ActivityScenario.launch(MainActivity::class.java).use { scenario ->
                lateinit var access: WalletPasscode
                scenario.onActivity { access = WalletPasscode(it, worker, id) }
                fun call(method: String, args: Any? = null, rejected: Boolean = false): Any? {
                    val latch = CountDownLatch(1)
                    var response: Any? = null
                    var failure: String? = null
                    val callback = object : MethodChannel.Result {
                        override fun success(result: Any?) { response = result; latch.countDown() }
                        override fun error(code: String, message: String?, details: Any?) {
                            failure = message ?: code
                            latch.countDown()
                        }
                        override fun notImplemented() = fail("Missing method")
                    }
                    instrumentation.runOnMainSync {
                        access.handle(MethodCall("passcode.$method", args), callback)
                    }
                    assertTrue(latch.await(15, TimeUnit.SECONDS))
                    assertEquals(method, rejected, failure != null)
                    return failure ?: response
                }
                assertEquals(false, (call("status") as Map<*, *>)["configured"])
                val credential = call("create", "001234") as String
                assertNotEquals("001234", credential)
                assertFalse(prefs.all.containsValue(credential))
                assertEquals(credential, call("unlock", "001234"))
                call("enableFace", "invalid", true)
                call("change", mapOf("credential" to "invalid", "pin" to "123456"), true)
                assertEquals(credential, call("change", mapOf("credential" to credential, "pin" to "123456")))
                scenario.onActivity { access = WalletPasscode(it, worker, id) }
                call("unlock", "001234", true)
                assertEquals(credential, call("unlock", "123456"))
                repeat(5) { call("unlock", "000000", true) }
                assertTrue((call("unlock", "123456", true) as String).startsWith("Try again in"))
            }
        } finally {
            worker.shutdownNow()
            prefs.edit().clear().commit()
            KeyStore.getInstance("AndroidKeyStore").apply {
                load(null)
                deleteEntry("$id.pin.v1")
            }
        }
    }
}
