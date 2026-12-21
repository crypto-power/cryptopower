package com.dreacotdigital.cryptopower_flutter

import android.os.Bundle
import android.view.WindowManager
import flutterbridge.Flutterbridge
import flutterbridge.Service
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Protect wallet secrets in screenshots, screen recordings and Recents.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
    }

    private val worker = Executors.newSingleThreadExecutor()
    private var service: Service? = null
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val root = applicationContext.filesDir.absolutePath
        channel = MethodChannel(engine.dartExecutor.binaryMessenger,
            "com.dreacotdigital.cryptopower_flutter/wallet").also { ch ->
            ch.setMethodCallHandler { call, result ->
                worker.execute {
                    try {
                        val response = when (call.method) {
                            "initialize" -> {
                                check(service == null)
                                service = Flutterbridge.newService(root, call.arguments as String)
                                null
                            }
                            "call" -> checkNotNull(service).call(call.arguments as String)
                            "close" -> { closeService(); null }
                            else -> { result.notImplemented(); return@execute }
                        }
                        result.success(response)
                    } catch (_: Exception) {
                        result.error("wallet", "Wallet backend request failed", null)
                    }
                }
            }
        }
    }

    private fun closeService() {
        service?.close()
        service = null
    }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        worker.execute { closeService() }
        worker.shutdown()
        super.cleanUpFlutterEngine(engine)
    }
}
