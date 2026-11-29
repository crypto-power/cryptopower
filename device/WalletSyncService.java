package org.gioui.x.device;

import android.Manifest;
import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.util.Log;
import android.view.View;
import java.lang.ref.WeakReference;

public final class WalletSyncService extends Service {
    private static final String CHANNEL = "wallet-sync";
    private static final int NOTIFICATION = 1024;
    private static final int NOTIFICATION_PERMISSION_REQUEST = 1025;
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static WeakReference<Activity> activity = new WeakReference<>(null);
    private static WalletSyncService running;
    private static boolean starting;
    private static boolean active;
    private static boolean timedOut;
    private static boolean askedPermission;
    private static int progress;
    private PowerManager.WakeLock wakeLock;
    private boolean finishing;

    public static void bindActivity(View view) {
        MAIN.post(() -> {
            Context context = view == null ? null : view.getContext();
            activity = new WeakReference<>(context instanceof Activity ? (Activity) context : null);
            if (view != null) {
                Context appContext = context.getApplicationContext();
                view.getViewTreeObserver().addOnWindowFocusChangeListener(focused -> {
                    if (focused && active && running == null && !starting) {
                        timedOut = false;
                        update(appContext, progress, false);
                    }
                });
            }
        });
    }

    public static void update(Context context, int percent, boolean userInitiated) {
        MAIN.post(() -> {
            active = true;
            progress = percent;
            Activity foreground = activity.get();
            boolean interactive = userInitiated && foreground != null && foreground.hasWindowFocus();
            if (interactive) {
                timedOut = false;
            }
            if (running != null) {
                running.manager().notify(NOTIFICATION, running.notification());
            } else if (!starting && !timedOut) {
                Intent intent = new Intent(context, WalletSyncService.class);
                try {
                    starting = Build.VERSION.SDK_INT >= 26
                            ? context.startForegroundService(intent) != null : context.startService(intent) != null;
                } catch (IllegalStateException | SecurityException e) {
                    Log.w("CryptoPower", "Could not start wallet sync service", e);
                }
            }
            if (interactive && !askedPermission && Build.VERSION.SDK_INT >= 33 &&
                    foreground.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                            != PackageManager.PERMISSION_GRANTED) {
                askedPermission = true;
                foreground.requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},
                        NOTIFICATION_PERMISSION_REQUEST);
            }
        });
    }

    public static void finish() {
        MAIN.post(() -> {
            active = false;
            if (running != null) {
                running.finishing = true;
                running.stopSelf();
            }
        });
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        starting = false;
        running = this;
        if (Build.VERSION.SDK_INT >= 26) {
            manager().createNotificationChannel(new NotificationChannel(CHANNEL, "Wallet sync",
                    NotificationManager.IMPORTANCE_LOW));
        }
        startForeground(NOTIFICATION, notification());
        if (!active) {
            stopSelf();
        } else if (wakeLock == null) {
            PowerManager power = (PowerManager) getSystemService(POWER_SERVICE);
            wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, getPackageName() + ":wallet-sync");
            wakeLock.acquire();
        }
        return START_NOT_STICKY;
    }

    // Android 15 calls this when the app reaches the dataSync time limit.
    public void onTimeout(int startId, int foregroundServiceType) {
        timedOut = true;
        stopSelf();
    }

    @Override public void onDestroy() {
        running = null;
        if (wakeLock != null && wakeLock.isHeld()) {
            wakeLock.release();
        }
        stopForeground(true);
        super.onDestroy();
        if (finishing && active) {
            update(getApplicationContext(), progress, false);
        }
    }

    @Override public IBinder onBind(Intent intent) {
        return null;
    }

    private NotificationManager manager() {
        return (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
    }

    private Notification notification() {
        Notification.Builder notification = Build.VERSION.SDK_INT >= 26
                ? new Notification.Builder(this, CHANNEL) : new Notification.Builder(this);
        Intent launch = getPackageManager().getLaunchIntentForPackage(getPackageName());
        if (launch != null) {
            launch.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
            notification.setContentIntent(PendingIntent.getActivity(this, 0, launch,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        }
        return notification.setSmallIcon(android.R.drawable.stat_notify_sync)
                .setContentTitle("CryptoPower wallet sync")
                .setContentText(progress < 0 ? "Connecting to peers" : progress + "% complete")
                .setProgress(100, Math.max(0, progress), progress < 0)
                .setOnlyAlertOnce(true)
                .setOngoing(true)
                .setShowWhen(false)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .build();
    }
}
