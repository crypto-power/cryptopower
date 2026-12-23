package com.dreacotdigital.cryptopower_flutter

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import flutterbridge.Flutterbridge
import flutterbridge.Service
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Protect wallet secrets in screenshots, screen recordings and Recents.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
    }

    private val alerts by lazy { getSystemService(NotificationManager::class.java) }
    private var alertPermission: MethodChannel.Result? = null
    @Volatile private var foreground = false
    private var syncProgress: SyncProgress? = null
    private var syncPermissionPending = false
    private var askedForAlerts = false
    private var detached = false

    private companion object {
        const val transactions = "wallet_transactions"
        const val alertID = 241
        const val permissionRequest = 242
        const val syncPermissionRequest = 244
    }

    override fun onResume() {
        super.onResume()
        foreground = true
        alerts.cancel(alertID)
        syncProgress?.let {
            showSync(it)
            WalletSyncService.repost()
        }
    }

    override fun onPause() {
        foreground = false
        super.onPause()
    }

    private fun alertsAllowed(): Boolean {
        if (Build.VERSION.SDK_INT >= 24 && !alerts.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= 26 &&
            alerts.getNotificationChannel(transactions)?.importance == NotificationManager.IMPORTANCE_NONE
        ) return false
        return Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestAlerts(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            if (alertPermission != null || syncPermissionPending) {
                result.success(false)
                return
            }
            alertPermission = result
            askedForAlerts = true
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), permissionRequest)
        } else {
            result.success(alertsAllowed())
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == syncPermissionRequest) syncPermissionPending = false
        if ((requestCode == syncPermissionRequest || requestCode == permissionRequest) &&
            grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        ) {
            WalletSyncService.repost()
        }
        if (requestCode == permissionRequest) {
            alertPermission?.success(alertsAllowed())
            alertPermission = null
        }
    }

    @Suppress("DEPRECATION")
    private fun notifyTransaction() {
        if (foreground || isFinishing || isDestroyed || !alertsAllowed()) return
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            alerts.createNotificationChannel(
                NotificationChannel(transactions, "Wallet transactions", NotificationManager.IMPORTANCE_DEFAULT)
            )
            Notification.Builder(this, transactions)
        } else {
            Notification.Builder(this)
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notification = builder.setSmallIcon(R.drawable.ic_wallet_notification)
            .setContentTitle(applicationInfo.loadLabel(packageManager))
            .setContentText("New wallet transaction")
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(open)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .build()
        try {
            alerts.notify(alertID, notification)
        } catch (_: SecurityException) {
            // Permission may have changed since the check.
        }
    }

    private fun showSync(state: SyncProgress?) {
        if (detached || isFinishing || isDestroyed) return
        syncProgress = state
        WalletSyncService.publish(applicationContext, state, foreground)
        if (state != null && foreground && Build.VERSION.SDK_INT >= 33 &&
            !askedForAlerts && alertPermission == null &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
            !shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)
        ) {
            askedForAlerts = true
            syncPermissionPending = true
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), syncPermissionRequest)
        }
    }

    // Flutter polls while visible. Continue on the existing serial Go worker
    // when the route is suspended, without opening another wallet database.
    private val worker = Executors.newSingleThreadScheduledExecutor()
    private val access by lazy { WalletPasscode(this, worker) }
    private val sync = SyncTracker()
    private var backgroundPoll: ScheduledFuture<*>? = null

    private fun publishSync() {
        val state = sync.progress
        if (state == null) {
            backgroundPoll?.cancel(false)
            backgroundPoll = null
        } else if (backgroundPoll == null && !worker.isShutdown) {
            backgroundPoll = worker.scheduleWithFixedDelay({
                if (!foreground && WalletSyncService.isRunning) service?.let { wallet ->
                    sync.poll { wallet.call(it) }
                    publishSync()
                }
            }, 3, 3, TimeUnit.SECONDS)
        }
        runOnUiThread { showSync(state) }
    }

    private fun walletCall(payload: String): String {
        val reply = checkNotNull(service).call(payload)
        val previous = sync.progress
        sync.observe(payload, reply)
        if (sync.progress != previous) publishSync()
        return reply
    }

    private var service: Service? = null
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val root = applicationContext.filesDir.absolutePath
        channel = MethodChannel(engine.dartExecutor.binaryMessenger,
            "com.dreacotdigital.cryptopower_flutter/wallet").also { ch ->
            ch.setMethodCallHandler { call, result ->
                if (call.method.startsWith("passcode.")) {
                    access.handle(call, result)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "requestTransactionAlerts" -> {
                        requestAlerts(result)
                        return@setMethodCallHandler
                    }
                    "transactionAlertsAllowed" -> {
                        result.success(alertsAllowed())
                        return@setMethodCallHandler
                    }
                }
                worker.execute {
                    try {
                        val response = when (call.method) {
                            "initialize" -> {
                                check(service == null)
                                service = Flutterbridge.newService(root, call.arguments as String).also { wallet ->
                                    wallet.setTransactionNotifier {
                                        runOnUiThread { notifyTransaction() }
                                    }
                                }
                                null
                            }
                            "call" -> walletCall(call.arguments as String)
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
        sync.clear()
        publishSync()
        service?.setTransactionNotifier(null)
        service?.close()
        service = null
    }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        access.cancel()
        detached = true
        WalletSyncService.publish(applicationContext, null, false)
        alertPermission?.success(false)
        alertPermission = null
        channel?.setMethodCallHandler(null)
        worker.execute {
            closeService()
            worker.shutdown()
        }
        super.cleanUpFlutterEngine(engine)
    }
}
