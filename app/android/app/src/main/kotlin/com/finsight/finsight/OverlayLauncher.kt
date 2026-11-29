package com.finsight.finsight

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import flutter.overlay.window.flutter_overlay_window.OverlayService
import flutter.overlay.window.flutter_overlay_window.WindowSetup
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.BasicMessageChannel
import io.flutter.plugin.common.JSONMessageCodec
import kotlin.math.abs
import kotlin.math.roundToInt

object OverlayLauncher {
    private const val TAG = "FinSightOverlay"
    private const val CACHED_ENGINE_TAG = "myCachedEngine"
    private const val MESSENGER_TAG = "x-slayer/overlay_messenger"
    private const val DEFAULT_XY = -6
    private const val FALLBACK_CHANNEL_ID = "finsight_payment_alerts"
    private const val FALLBACK_CHANNEL_NAME = "Payment alerts"

    private val mainHandler = Handler(Looper.getMainLooper())

    fun canDrawOverlays(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            Settings.canDrawOverlays(context)
        } else {
            true
        }
    }

    fun showOverlay(
        context: Context,
        heightDp: Int,
        title: String,
        content: String,
        reloadPayload: Any? = null
    ): Map<String, Any?> {
        val nowMs = System.currentTimeMillis()
        if (!canDrawOverlays(context)) {
            PaymentNotificationStore.recordOverlayOutcome(context, "permission_missing", nowMs)
            Log.d(TAG, "showOverlay skipped: overlay permission missing")
            return mapOf("shown" to false, "error" to "PERMISSION")
        }

        val density = context.resources.displayMetrics.density
        val heightPx = (heightDp * density).roundToInt().coerceAtLeast(1)

        val setup = WindowSetup.getInstance()
        setup.setWidth(-1)
        setup.setHeight(heightPx)
        setup.setEnableDrag(false)
        setup.setDismissConfig(null)
        setup.setGravityFromAlignment("topCenter")
        setup.setFlag("defaultFlag")
        setup.setOverlayTitle(title)
        setup.setOverlayContent(content)
        setup.setPositionGravity("none")
        setup.setNotificationVisibility("visibilitySecret")
        setup.setNotificationIcon(null)

        val alreadyRunning = OverlayService.isRunning
        if (!alreadyRunning) {
            val intent = Intent(context, OverlayService::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
                putExtra("startX", DEFAULT_XY)
                putExtra("startY", DEFAULT_XY)
            }
            try {
                ContextCompat.startForegroundService(context, intent)
            } catch (t: Throwable) {
                val errName = t.javaClass.simpleName
                PaymentNotificationStore.recordOverlayOutcome(context, "error:$errName", nowMs)
                Log.w(TAG, "startForegroundService failed: $errName")
                return mapOf("shown" to false, "error" to errName)
            }
        }

        if (reloadPayload != null) {
            notifyOverlayReload(reloadPayload)
        }

        PaymentNotificationStore.recordOverlayOutcome(context, "shown", nowMs)
        Log.d(TAG, "showOverlay dispatched (alreadyRunning=$alreadyRunning, heightPx=$heightPx)")
        return mapOf("shown" to true, "alreadyRunning" to alreadyRunning)
    }

    fun notifyOverlayReload(reloadPayload: Any): Boolean {
        val engine = FlutterEngineCache.getInstance().get(CACHED_ENGINE_TAG) ?: return false
        val executor = engine.dartExecutor
        mainHandler.post {
            try {
                BasicMessageChannel(executor, MESSENGER_TAG, JSONMessageCodec.INSTANCE)
                    .send(mapOf("reload" to reloadPayload))
            } catch (t: Throwable) {
                Log.w(TAG, "notifyOverlayReload failed: ${t.javaClass.simpleName}")
            }
        }
        return true
    }

    fun isOverlayActive(): Boolean = OverlayService.isRunning

    fun showFallbackNotification(
        context: Context,
        notificationId: Int,
        title: String,
        body: String
    ): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                Log.d(TAG, "showFallbackNotification skipped: POST_NOTIFICATIONS denied")
                return false
            }
        }

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val existing = manager.getNotificationChannel(FALLBACK_CHANNEL_ID)
            if (existing == null) {
                val channel = NotificationChannel(
                    FALLBACK_CHANNEL_ID,
                    FALLBACK_CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Alerts for newly detected payments when popup overlay is unavailable"
                    lockscreenVisibility = Notification.VISIBILITY_PRIVATE
                }
                manager.createNotificationChannel(channel)
            }
        }

        val launchIntent = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
            ?.apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            } ?: Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }

        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val safeNotifId = 10_000 + (abs(notificationId) % 90_000)
        val pendingIntent = PendingIntent.getActivity(context, safeNotifId, launchIntent, pendingFlags)

        val publicVersion = NotificationCompat.Builder(context, FALLBACK_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("New payment detected")
            .setContentText("Open FinSight to categorize")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setAutoCancel(true)
            .build()

        val notification = NotificationCompat.Builder(context, FALLBACK_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setContentIntent(pendingIntent)
            .setAutoCancel(true)
            .build()

        return try {
            manager.notify(safeNotifId, notification)
            PaymentNotificationStore.recordOverlayOutcome(
                context,
                "fallback_notif",
                System.currentTimeMillis()
            )
            true
        } catch (t: Throwable) {
            Log.w(TAG, "showFallbackNotification failed: ${t.javaClass.simpleName}")
            false
        }
    }
}
