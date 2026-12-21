package com.dreacotdigital.cryptopower_flutter

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log

/** Keeps an existing in-process wallet sync visible. Never creates a second Go service. */
class WalletSyncService : Service() {
    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private var wakeLock: PowerManager.WakeLock? = null

    // Accessed only on the main thread. No wallet or Activity references.
    internal companion object {
        private const val CHANNEL = "wallet_sync"
        private const val ID = 243
        @Volatile private var running: WalletSyncService? = null
        val isRunning get() = running != null
        private var starting = false
        private var progress: SyncProgress? = null

        // Android may discard the initial post while POST_NOTIFICATIONS
        // is pending. Do not wait for a new peer or block to post it again.
        fun repost() {
            progress?.let { running?.refresh(it) }
        }

        fun publish(context: Context, next: SyncProgress?, visible: Boolean) {
            val changed = next != progress
            progress = next
            val service = running
            if (next == null) {
                running = null
                service?.stopSelf()
            } else if (service != null) {
                if (changed) service.refresh(next)
            } else if (visible && !starting) {
                val intent = Intent(context, WalletSyncService::class.java)
                try {
                    starting = if (Build.VERSION.SDK_INT >= 26) {
                        context.startForegroundService(intent) != null
                    } else {
                        context.startService(intent) != null
                    }
                } catch (_: IllegalStateException) {
                    Log.w("CryptoPower", "Wallet sync service cannot start while backgrounded")
                } catch (_: SecurityException) {
                    Log.w("CryptoPower", "Wallet sync foreground service unavailable")
                }
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        starting = false
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Wallet sync", NotificationManager.IMPORTANCE_LOW)
            )
        }
        // A fast sync may already have finished before Android starts us.
        val current = progress
        try {
            startForeground(ID, notification(current ?: SyncProgress(0, true, 0)))
            if (current == null) {
                stopSelf(startId)
            } else {
                running = this
                keepAwake(current)
            }
        } catch (_: IllegalStateException) {
            stopSelf(startId)
        } catch (_: SecurityException) {
            stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    private fun refresh(state: SyncProgress) {
        keepAwake(state)
        try {
            manager.notify(ID, notification(state))
        } catch (_: SecurityException) {
            // Notification permission can be revoked during a sync.
        }
    }

    private fun keepAwake(state: SyncProgress) {
        if (state.connecting) {
            releaseLock()
            return
        }
        // Only renew when progress changes. A stalled sync must let the CPU sleep.
        val lock = wakeLock ?: getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:wallet-sync")
            .also { it.setReferenceCounted(false); wakeLock = it }
        lock.acquire(120_000L)
    }

    private fun releaseLock() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
    }

    @Suppress("DEPRECATION")
    private fun notification(state: SyncProgress): Notification {
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL)
            else Notification.Builder(this)
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        val launch = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val open = PendingIntent.getActivity(this, ID, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return builder.setSmallIcon(R.drawable.ic_wallet_notification)
            .setContentTitle("CryptoPower wallet sync")
            .setContentText(state.text)
            .setProgress(100_000, state.units, state.units == 0)
            .setContentIntent(open)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .build()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf()
    }

    override fun onDestroy() {
        if (running === this) running = null
        releaseLock()
        @Suppress("DEPRECATION")
        if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
        else stopForeground(true)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
