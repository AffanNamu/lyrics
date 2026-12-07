package com.lyricsstudio.background_render

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/** Foreground service: keeps the app's process (and FFmpeg) running with a progress notification. */
class RenderService : Service() {
    companion object {
        const val ACTION_START = "start"
        const val ACTION_UPDATE = "update"
        private const val CHANNEL = "render"
        private const val CHANNEL_DONE = "render_done"
        private const val ID = 4711
        private const val ID_DONE = 4712
        @Volatile var running = false
        private var title = "Rendering video"

        fun stop(context: Context, success: Boolean, message: String?) {
            if (!running) return
            running = false
            context.stopService(Intent(context, RenderService::class.java))
            // Tell the user when it finished while they were away.
            val nm = context.getSystemService(NotificationManager::class.java) ?: return
            ensureChannels(context, nm)
            val text = message ?: if (success) "Your video is ready in My Videos" else "Rendering stopped — open the app to try again"
            nm.notify(ID_DONE, builder(context, CHANNEL_DONE).setContentTitle(if (success) "Video ready" else title)
                .setContentText(text).setSmallIcon(if (success) android.R.drawable.stat_sys_download_done else android.R.drawable.stat_notify_error)
                .setAutoCancel(true).setContentIntent(openApp(context)).build())
        }

        private fun ensureChannels(c: Context, nm: NotificationManager) {
            if (Build.VERSION.SDK_INT < 26) return
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Rendering progress", NotificationManager.IMPORTANCE_LOW))
            nm.createNotificationChannel(NotificationChannel(CHANNEL_DONE, "Finished videos", NotificationManager.IMPORTANCE_DEFAULT))
        }

        @Suppress("DEPRECATION")
        private fun builder(c: Context, channel: String): Notification.Builder =
            if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, channel) else Notification.Builder(c)

        private fun openApp(c: Context): PendingIntent? {
            val launch = c.packageManager.getLaunchIntentForPackage(c.packageName) ?: return null
            return PendingIntent.getActivity(c, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NotificationManager::class.java)
        ensureChannels(this, nm)
        val fraction = intent?.getDoubleExtra("fraction", 0.0) ?: 0.0
        val subtitle = intent?.getStringExtra("subtitle") ?: ""
        if (intent?.action == ACTION_START || !running) {
            title = intent?.getStringExtra("title") ?: title
            running = true
            nm.cancel(ID_DONE)
            val n = notification(fraction, subtitle)
            when {
                Build.VERSION.SDK_INT >= 35 -> startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING)
                Build.VERSION.SDK_INT >= 29 -> startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
                else -> startForeground(ID, n)
            }
            if (wakeLock == null) {
                // Keep the CPU on with the screen off (released when the render ends; 3 h safety limit).
                wakeLock = (getSystemService(POWER_SERVICE) as PowerManager).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "lyrics:render").apply { acquire(3 * 60 * 60 * 1000L) }
            }
        } else {
            nm.notify(ID, notification(fraction, subtitle))
        }
        return START_NOT_STICKY
    }

    private fun notification(fraction: Double, subtitle: String): Notification =
        builder(this, CHANNEL).setContentTitle(title).setContentText(subtitle)
            .setSmallIcon(android.R.drawable.stat_sys_upload)
            .setProgress(1000, (fraction.coerceIn(0.0, 1.0) * 1000).toInt(), fraction <= 0.0)
            .setOngoing(true).setOnlyAlertOnce(true).setContentIntent(openApp(this)).build()

    // A long render may hit the Android 15 time limit for this service type: stop cleanly instead of crashing.
    override fun onTimeout(startId: Int, fgsType: Int) { stopSelf() }

    override fun onDestroy() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        running = false
        super.onDestroy()
    }
}
